"""HTTP API (payload 2.0) in and out: identity, authorization, answers, errors and the access log."""

import json
import logging
import uuid
from collections.abc import Callable, Mapping
from dataclasses import dataclass, replace
from typing import Any, Protocol

from secrets_portal.application.use_cases.authorize import Authorizer, Decision
from secrets_portal.domain.access import Access
from secrets_portal.domain.causes import Cause
from secrets_portal.domain.errors import IdentityUnavailableError
from secrets_portal.domain.notice import printable

PROVIDER_PREFIX = "IdentityCenter_"
# The only kind of JWT that carries the user name.
REQUIRED_USE = "id"
# Why the access line of a 401 names a subject.
WRONG_KIND = "not_id_token"

Response = dict[str, Any]
# Seconds left of the invocation.
TimeLeft = Callable[[], float]


def _none_left() -> float:
    """Without the context of Lambda no write starts."""
    return 0.0


class App(Protocol):
    def __call__(self, event: Mapping[str, Any], time_left: TimeLeft = ...) -> Response: ...


_access_log = logging.getLogger("secrets_portal.audit")
_log = logging.getLogger("secrets_portal.api")


@dataclass(frozen=True)
class Caller:
    sub: str
    # None when the token does not come from Identity Center.
    user_name: str | None
    # Of the invocation of this request.
    time_left: TimeLeft = _none_left


Handle = Callable[[Mapping[str, Any], Caller, Decision], Response]
# Answers a request whose access was refused or could not be checked, for a route that records its attempts.
Refused = Callable[[Mapping[str, Any], Caller, Decision, Cause], Response]


@dataclass(frozen=True)
class Route:
    handle: Handle
    required: Access
    # Ask the directory now instead of using a remembered decision.
    live: bool = False
    refused: Refused | None = None


def answer(status: int, payload: Mapping[str, Any]) -> Response:
    body = json.dumps(payload, separators=(",", ":"))
    headers = {"content-type": "application/json", "cache-control": "no-store"}
    return {"statusCode": status, "headers": headers, "body": body}


def reference_of(event: Mapping[str, Any]) -> str:
    context = event.get("requestContext")
    request_id = context.get("requestId") if isinstance(context, dict) else None
    return request_id if isinstance(request_id, str) and request_id else uuid.uuid4().hex


def error(status: int, code: str, event: Mapping[str, Any]) -> Response:
    """Answer an error. The body depends only on the code and the reference."""
    return answer(status, {"error": {"code": code, "reference": reference_of(event)}})


def _caller(event: Mapping[str, Any]) -> Caller | None:
    """Read the claims the JWT authorizer verified; nothing comes from headers, query or body."""
    try:
        claims = event["requestContext"]["authorizer"]["jwt"]["claims"]
        sub, token_use = claims["sub"], claims["token_use"]
        name = claims.get("cognito:username")
    except KeyError, TypeError, AttributeError:
        return None
    if token_use != REQUIRED_USE or not isinstance(sub, str) or not sub:
        return None
    if not isinstance(name, str) or not name.startswith(PROVIDER_PREFIX):
        return Caller(sub, None)
    return Caller(sub, name.removeprefix(PROVIDER_PREFIX) or None)


def _refused_subject(event: Mapping[str, Any]) -> str | None:
    """The subject in the verified claims of a request that got no caller, safe to log."""
    try:
        sub = event["requestContext"]["authorizer"]["jwt"]["claims"]["sub"]
    except KeyError, TypeError:
        return None
    return printable(sub) if isinstance(sub, str) and sub else None


def _record(route: object, response: Response, event: Mapping[str, Any], caller: Caller | None) -> Response:
    status = response["statusCode"]
    result = "ok" if status == 200 else str(status)
    sub = caller.sub if caller else _refused_subject(event)
    reason = WRONG_KIND if caller is None and sub else None
    extra = {"route": route, "result": result, "reference": reference_of(event), "sub": sub, "reason": reason}
    _access_log.info("access", extra=extra)
    return response


def serve(routes: Mapping[str, Route], authorizer: Authorizer) -> App:
    """The app of one function: authorize first, and only then reach the handle of the route."""

    def respond(route: Route, event: Mapping[str, Any], caller: Caller) -> Response:
        decision = Decision(Access.NONE)
        if caller.user_name is not None:
            ask = authorizer.decide if route.live else authorizer.remembered
            try:
                decision = ask(caller.user_name)
            except IdentityUnavailableError as failure:
                if route.refused is None:
                    raise
                _log.error("identity_unavailable", extra={"error": str(failure), "reference": reference_of(event)})
                return route.refused(event, caller, decision, Cause.ACCESS_NOT_VERIFIED)
        if caller.user_name is None or decision.access < route.required:
            if route.refused is not None:
                return route.refused(event, caller, decision, Cause.NOT_ALLOWED)
            return error(403, "no_access", event)
        return route.handle(event, caller, decision)

    def app(event: Mapping[str, Any], time_left: TimeLeft = _none_left) -> Response:
        key = event.get("routeKey")
        # Only a known route key reaches the logs.
        name = key if isinstance(key, str) and key in routes else None
        caller: Caller | None = None
        try:
            caller = _caller(event)
            if caller is not None:
                caller = replace(caller, time_left=time_left)
            if caller is None:
                # The gateway answers 401 without a code; so does the function.
                response: Response = {"statusCode": 401, "headers": {"cache-control": "no-store"}}
            elif name is None:
                response = error(400, "bad_request", event)
            else:
                response = respond(routes[name], event, caller)
        except IdentityUnavailableError as failure:
            _log.error("identity_unavailable", extra={"error": str(failure), "reference": reference_of(event)})
            response = error(503, "access_not_verified", event)
        except Exception as failure:
            # Only the type: the message of an unexpected error can quote the data.
            _log.error("unexpected_error", extra={"error": type(failure).__name__, "reference": reference_of(event)})
            response = error(500, "internal_error", event)
        return _record(name, response, event, caller)

    return app

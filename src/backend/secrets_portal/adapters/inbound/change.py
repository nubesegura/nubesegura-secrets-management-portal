"""Routes of the change function.

`GET /api/secrets`, `GET /api/secret`, `POST /api/changes` and `POST /api/renewals`.
"""

import base64
import binascii
import json
import logging
import uuid
from collections.abc import Mapping
from typing import Any

from secrets_portal.adapters.inbound.api import (
    App,
    Caller,
    Response,
    Route,
    answer,
    error,
    reference_of,
    serve,
)
from secrets_portal.adapters.inbound.renewals import shown_entry
from secrets_portal.application.use_cases.authorize import Authorizer, Decision
from secrets_portal.application.use_cases.change_secret import (
    Answer,
    ChangeRequest,
    ChangeSecret,
    NotRecordedError,
    Person,
)
from secrets_portal.application.use_cases.edit_register import EditRegister
from secrets_portal.application.use_cases.read_secrets import ReadSecrets
from secrets_portal.domain.access import Access
from secrets_portal.domain.causes import AttemptError, Cause
from secrets_portal.domain.renewals import Code, Refused, Renewal, Request, parse

MAX_BODY_BYTES = 100_000
MAX_EDIT_BYTES = 4096
_FIELDS = ("context", "wrapped_key", "iv", "ciphertext")
# The HTTP answer of each refusal that is recorded.
_REFUSALS = {
    Cause.NOT_ALLOWED: (403, "no_access"),
    Cause.ACCESS_NOT_VERIFIED: (503, "access_not_verified"),
    Cause.BAD_REQUEST: (400, "bad_request"),
    Cause.TOO_LARGE: (413, "too_large"),
}

# The status of each refusal of an edit of the register.
_EDIT_STATUS = {
    Code.BAD_REQUEST: 400,
    Code.DATE_INVALID: 400,
    Code.REASON_INVALID: 400,
    Code.SECRET_NOT_AVAILABLE: 404,
    Code.NOT_CHANGEABLE: 409,
    Code.ALREADY_REGISTERED: 409,
    Code.CHANGED_MEANWHILE: 409,
    Code.ACCOUNT_NOT_AVAILABLE: 503,
    Code.NOT_RECORDED: 503,
    Code.NOT_CONFIRMED: 503,
}

_log = logging.getLogger("secrets_portal.changes")
_edit_log = logging.getLogger("secrets_portal.renewals")


def _query(event: Mapping[str, Any], *names: str) -> list[str] | None:
    """The values of exactly these parameters, or None."""
    query = event.get("queryStringParameters") or {}
    if set(query) != set(names) or not all(query[name] for name in names):
        return None
    return [query[name] for name in names]


def _stamp(value: Any) -> str | None:
    return value.strftime("%Y-%m-%dT%H:%M:%SZ") if value else None


def _renewal(renewal: Renewal | None) -> dict[str, Any] | None:
    if renewal is None:
        return None
    return {"status": renewal.status.value, "next_date": renewal.next_date and renewal.next_date.isoformat()}


def _read_failure(event: Mapping[str, Any], failure: AttemptError) -> Response:
    if failure.cause is Cause.SECRET_NOT_AVAILABLE:
        return error(404, "secret_not_available", event)
    return error(503, "account_not_available", event)


def _body(event: Mapping[str, Any]) -> tuple[ChangeRequest | None, str | None, Cause | None]:
    """The request, or why it is refused with whatever context it had."""
    text = event.get("body") or ""
    try:
        raw = base64.b64decode(text) if event.get("isBase64Encoded") else text.encode()
        if len(raw) > MAX_BODY_BYTES:
            return None, None, Cause.TOO_LARGE
        document = json.loads(raw.decode())
    except ValueError, RecursionError:
        return None, None, Cause.BAD_REQUEST
    context = document.get("context") if isinstance(document, dict) else None
    if not isinstance(context, str):
        context = None
    try:
        if not isinstance(document, dict) or set(document) != set(_FIELDS) or context is None:
            raise ValueError
        context.encode()
        wrapped_key, iv, ciphertext = (_decoded(document[name]) for name in _FIELDS[1:])
    except ValueError:
        return None, context, Cause.BAD_REQUEST
    return ChangeRequest(context, wrapped_key, iv, ciphertext), context, None


def _decoded(value: object) -> bytes:
    if not isinstance(value, str):
        raise ValueError
    try:
        return base64.b64decode(value, validate=True)
    except binascii.Error as failure:
        raise ValueError from failure


def _edit_request(event: Mapping[str, Any]) -> Request:
    text = event.get("body") or ""
    try:
        raw = base64.b64decode(text) if event.get("isBase64Encoded") else text.encode()
        document = raw.decode()
    except ValueError as failure:
        raise Refused(Code.BAD_REQUEST) from failure
    if len(raw) > MAX_EDIT_BYTES:
        raise Refused(Code.BAD_REQUEST)
    return parse(document)


def _log_edit(event: Mapping[str, Any], caller: Caller, edit_id: str | None, result: str) -> None:
    extra = {"change_id": edit_id, "result": result, "sub": caller.sub, "reference": reference_of(event)}
    _edit_log.info("renewal_edit", extra=extra)


def change_app(authorizer: Authorizer, read: ReadSecrets, change: ChangeSecret, edit: EditRegister) -> App:
    def secrets(event: Mapping[str, Any], _: Caller, decision: Decision) -> Response:
        query = _query(event, "account")
        if query is None:
            return error(400, "bad_request", event)
        try:
            found, complete = read.enabled(query[0], decision.user_id or "")
        except AttemptError:
            return error(503, "account_not_available", event)
        listed = [
            {
                "secret": state.secret,
                "name": state.name,
                "description": state.description,
                "last_changed": _stamp(state.last_changed),
                "changeable": why_not is None,
                "why_not": why_not,
            }
            for state, why_not in found
        ]
        return answer(200, {"account": query[0], "complete": complete, "secrets": listed})

    def secret(event: Mapping[str, Any], _: Caller, decision: Decision) -> Response:
        query = _query(event, "account", "secret")
        if query is None:
            return error(400, "bad_request", event)
        try:
            form = read.form(query[0], query[1], decision.user_id or "", f"sp-read-{uuid.uuid4().hex}")
        except AttemptError as failure:
            return _read_failure(event, failure)
        return answer(
            200,
            {
                "account": query[0],
                "secret": form.state.secret,
                "name": form.state.name,
                "changeable": form.why_not is None,
                "why_not": form.why_not,
                "expected_version": form.state.current_version,
                "key_id": form.key.key_id,
                "public_key": base64.b64encode(form.key.spki).decode(),
            },
        )

    def person(caller: Caller, decision: Decision) -> Person:
        return Person(caller.user_name or "unknown", caller.sub, decision.user_id)

    def answered(caller: Caller, done: Answer) -> Answer:
        extra = {"change_id": done.change_id, "result": done.result.value, "sub": caller.sub}
        _log.info("change", extra=extra | {"reason": done.cause and done.cause.value})
        return done

    def refused(event: Mapping[str, Any], caller: Caller, decision: Decision, cause: Cause) -> Response:
        _, context, _ = _body(event)
        try:
            done = answered(caller, change.refuse(person(caller, decision), context, cause))
        except NotRecordedError:
            return error(503, "not_recorded", event)
        # A repeat of an attempt of the same person: what happened with it, never "nothing changed".
        if done.repeated:
            return result_of(done)
        status, code = _REFUSALS[cause]
        return error(status, code, event)

    def result_of(done: Answer) -> Response:
        return answer(
            200,
            {
                "change_id": done.change_id,
                "result": done.result.value,
                "cause": done.cause and done.cause.value,
                "time": _stamp(done.time),
                "notice": "sent" if done.notice_sent else "failed",
                "renewal": _renewal(done.renewal),
            },
        )

    def changes(event: Mapping[str, Any], caller: Caller, decision: Decision) -> Response:
        request, _, problem = _body(event)
        if request is None:
            return refused(event, caller, decision, problem or Cause.BAD_REQUEST)
        try:
            done = change(person(caller, decision), request, caller.time_left)
        except NotRecordedError:
            return error(503, "not_recorded", event)
        return result_of(answered(caller, done))

    def renewals(event: Mapping[str, Any], caller: Caller, decision: Decision) -> Response:
        edit_id = None
        try:
            request = _edit_request(event)
            edit_id = request.edit_id
            done = edit(person(caller, decision), request)
        except Refused as refusal:
            _log_edit(event, caller, edit_id, refusal.code.value)
            return error(_EDIT_STATUS[refusal.code], refusal.code.value, event)
        _log_edit(event, caller, edit_id, "saved")
        entry = done.entry and shown_entry(done.entry, done.today)
        return answer(200, {"edit_id": edit_id, "entry": entry})

    def edit_refused(event: Mapping[str, Any], caller: Caller, _: Decision, cause: Cause) -> Response:
        try:
            edit_id = _edit_request(event).edit_id
        except Refused:
            edit_id = None
        status, code = _REFUSALS[cause]
        _log_edit(event, caller, edit_id, code)
        return error(status, code, event)

    routes = {
        "GET /api/secrets": Route(secrets, Access.SECOPS),
        "GET /api/secret": Route(secret, Access.SECOPS),
        # The directory is asked at each change: a removed user fails the next one.
        "POST /api/changes": Route(changes, Access.SECOPS, live=True, refused=refused),
        "POST /api/renewals": Route(renewals, Access.SECOPS, live=True, refused=edit_refused),
    }
    return serve(routes, authorizer)

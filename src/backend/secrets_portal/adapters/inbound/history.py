"""Routes of the history function: `GET /api/session` and `GET /api/history`."""

from collections.abc import Mapping, Sequence
from dataclasses import asdict
from typing import Any

from secrets_portal.adapters.inbound.api import App, Caller, Response, Route, answer, error, refusal, serve
from secrets_portal.application.use_cases.authorize import Authorizer, Decision
from secrets_portal.domain.access import Access
from secrets_portal.domain.accounts import Account


def history_app(authorizer: Authorizer, mode: str, accounts: Sequence[Account]) -> App:
    def session(event: Mapping[str, Any], caller: Caller, decision: Decision) -> Response:
        if event.get("queryStringParameters"):
            return error(400, "bad_request", event)
        shown = accounts if decision.access > Access.NONE else ()
        return answer(
            200,
            {
                "user_name": caller.user_name,
                "access": decision.access.name.lower(),
                "mode": mode,
                "accounts": [asdict(account) for account in shown],
            },
        )

    routes = {
        "GET /api/session": Route(session, Access.NONE),
        "GET /api/history": Route(refusal(503, "history_not_available"), Access.AUDITOR),
    }
    return serve(routes, authorizer)

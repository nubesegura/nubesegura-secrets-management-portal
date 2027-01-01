"""Routes of the change function. Each one refuses: no account is reached and no attempt is recorded yet."""

from secrets_portal.adapters.inbound.api import App, Route, refusal, serve
from secrets_portal.application.use_cases.authorize import Authorizer
from secrets_portal.domain.access import Access


def change_app(authorizer: Authorizer) -> App:
    unavailable = Route(refusal(503, "account_not_available"), Access.SECOPS)
    routes = {
        "GET /api/secrets": unavailable,
        "GET /api/secret": unavailable,
        # The directory is asked at each change: a removed user fails the next one.
        "POST /api/changes": Route(refusal(503, "not_recorded"), Access.SECOPS, live=True),
    }
    return serve(routes, authorizer)

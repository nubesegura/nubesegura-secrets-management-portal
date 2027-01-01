"""In-memory directory, API events and environment of the backend tests."""

import json
from collections.abc import Mapping, Sequence
from typing import Any

import pytest

from secrets_portal.application.ports.identity import DirectoryUser
from secrets_portal.domain.errors import IdentityUnavailableError

GROUP_IDS = {"SecOps": "id-SecOps", "Auditor": "id-Auditor"}


class Directory:
    """Users by exact name with their groups; `down` simulates a store that does not answer."""

    def __init__(self, **users: Sequence[str]) -> None:
        self.users: dict[str, Sequence[str]] = users
        self.disabled: set[str] = set()
        self.down = False
        self.lookups = 0

    def find_user(self, user_name: str, group_ids: Sequence[str]) -> DirectoryUser | None:
        self.lookups += 1
        if self.down:
            raise IdentityUnavailableError("ThrottlingException")
        # Like the real store, it ignores the case of the name.
        name = next((known for known in self.users if known.lower() == user_name.lower()), None)
        if name is None:
            return None
        held = frozenset(GROUP_IDS.get(group, f"id-{group}") for group in self.users[name]) & frozenset(group_ids)
        return DirectoryUser(f"user-{name}", name, name not in self.disabled, held)


def environment(**changes: str) -> dict[str, str]:
    values = {
        "IDENTITY_STORE_ID": "store-fake",
        "GROUP_IDS": json.dumps(GROUP_IDS),
        "MODE": "accounts",
        "ACCOUNT_SLUGS": "develop,production",
        "DEVELOP_ACCOUNT_ID": "111111111111",
        "PRODUCTION_ACCOUNT_ID": "222222222222",
    }
    return values | changes


def event(
    route_key: str,
    user: str | None = "IdentityCenter_sec",
    *,
    use: str = "id",
    query: Mapping[str, str] | None = None,
) -> dict[str, Any]:
    claims = {"sub": "sub-1", "token_use": use, "cognito:username": user}
    return {
        "routeKey": route_key,
        "queryStringParameters": query,
        "requestContext": {"requestId": "req-1", "authorizer": {"jwt": {"claims": claims}}},
    }


def body(response: Mapping[str, Any]) -> Any:
    return json.loads(response["body"])


@pytest.fixture
def directory() -> Directory:
    return Directory(sec=["SecOps"], aud=["Auditor"], both=["Auditor", "SecOps"], dev=["Developer"], off=["SecOps"])

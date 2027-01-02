"""In-memory directory, API events and environment of the backend tests."""

import json
from collections.abc import Mapping, Sequence
from typing import Any

import pytest
from aws_fakes import Register, Secrets, Table, Topic

from secrets_portal.adapters.inbound.api import App
from secrets_portal.adapters.outbound import dynamodb_edits
from secrets_portal.adapters.outbound.dynamodb_records import DynamoRecords
from secrets_portal.adapters.outbound.secrets_manager import SecretsAccounts
from secrets_portal.adapters.outbound.sns_notifier import SnsNotifier
from secrets_portal.application.ports.envelope import PublicKey
from secrets_portal.application.ports.identity import DirectoryUser
from secrets_portal.config.change import build_change
from secrets_portal.domain.causes import Cause, Rejected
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
        "RECORDS_TABLE": "table",
        "RENEWALS_TABLE": "register",
        "KEY_ID": "alias/fake",
        "ATTEMPTS_TOPIC_ARN": "arn:aws:sns:us-east-2:333333333333:topic",
    }
    return values | changes


def event(
    route_key: str,
    user: str | None = "IdentityCenter_sec",
    *,
    use: str = "id",
    query: Mapping[str, str] | None = None,
    subject: str = "sub-1",
) -> dict[str, Any]:
    claims = {"sub": subject, "token_use": use, "cognito:username": user}
    return {
        "routeKey": route_key,
        "queryStringParameters": query,
        "requestContext": {"requestId": "req-1", "authorizer": {"jwt": {"claims": claims}}},
    }


def closed_change(environ: Mapping[str, str], directory: Directory) -> App:
    """The change function over an empty fake AWS."""
    fake = Secrets()
    return build_change(
        environ,
        directory,
        envelope=Envelope(),
        accounts=SecretsAccounts(fake, {}, lambda _: fake),
        records=DynamoRecords(Table(), "table"),
        notifier=SnsNotifier(Topic(), "topic"),
    )


class Envelope:
    """The envelope without cryptography: the ciphertext is the value."""

    def public_key(self) -> PublicKey:
        return PublicKey("key-1", b"spki")

    def open(self, *, key_id: str, wrapped_key: bytes, iv: bytes, ciphertext: bytes, aad: bytes) -> str:
        if key_id != "key-1":
            raise Rejected(Cause.KEY_CHANGED)
        return ciphertext.decode()


def body(response: Mapping[str, Any]) -> Any:
    return json.loads(response["body"])


@pytest.fixture(autouse=True)
def region(monkeypatch: pytest.MonkeyPatch) -> None:
    """Lambda sets it; the SDK clients of the composition need one. No test calls AWS."""
    monkeypatch.setenv("AWS_DEFAULT_REGION", "us-east-2")


@pytest.fixture(autouse=True)
def register(monkeypatch: pytest.MonkeyPatch) -> Register:
    """The register of a change function that is composed without one: empty, and never AWS."""
    fake = Register()
    monkeypatch.setattr(dynamodb_edits, "create_client", lambda: fake)
    return fake


@pytest.fixture
def directory() -> Directory:
    return Directory(sec=["SecOps"], aud=["Auditor"], both=["Auditor", "SecOps"], dev=["Developer"], off=["SecOps"])

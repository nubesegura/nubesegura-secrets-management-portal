"""The Identity Store adapter, with a stubbed SDK client."""

from typing import Any

import pytest
from botocore.exceptions import ClientError, ConnectTimeoutError

from secrets_portal.adapters.outbound.identity_store import IdentityStoreDirectory, create_client
from secrets_portal.domain.errors import IdentityUnavailableError


def client_error(code: str, **extra: str) -> ClientError:
    response: Any = {"Error": {"Code": code, "Message": "MARKED"}, **extra}
    return ClientError(response, "Operation")


class Client:
    def __init__(self, *failures: Exception, status: str = "ENABLED", answered: int = 2) -> None:
        self.failures = list(failures)
        self.status = status
        self.answered = answered

    def get_user_id(self, **_: Any) -> dict[str, str]:
        if self.failures:
            raise self.failures.pop(0)
        return {"UserId": "user-1"}

    def describe_user(self, **_: Any) -> dict[str, str]:
        return {"UserName": "sec", "UserStatus": self.status}

    def is_member_in_groups(self, **request: Any) -> dict[str, Any]:
        groups = request["GroupIds"][: self.answered]
        return {"Results": [{"GroupId": group, "MembershipExists": group == "a"} for group in groups]}


def find(client: Client) -> Any:
    return IdentityStoreDirectory(client, "store-fake", clock=lambda: 0.0).find_user("sec", ["a", "b"])


def test_user_with_groups_also_after_one_lost_call() -> None:
    user = find(Client(ConnectTimeoutError(endpoint_url="https://example.com")))
    assert (user.user_id, user.enabled, user.group_ids) == ("user-1", True, {"a"})


@pytest.mark.parametrize("status", [None, "SUSPENDED"])
def test_a_user_without_a_known_status_is_not_enabled(status: str | None) -> None:
    client = Client(status=status or "")
    if status is None:
        client.describe_user = lambda **_: {"UserName": "sec"}  # type: ignore[method-assign]
    client.is_member_in_groups = None  # type: ignore[assignment]
    assert find(client).enabled is False


def test_no_call_starts_when_it_could_end_too_late() -> None:
    client = Client(client_error("InternalServerException"))
    times = iter([0.0, 0.0, 5.0])
    directory = IdentityStoreDirectory(client, "store-fake", clock=lambda: next(times))
    with pytest.raises(IdentityUnavailableError):
        directory.find_user("sec", ["a", "b"])
    assert client.failures == []


@pytest.mark.parametrize("method", ["get_user_id", "is_member_in_groups"])
def test_an_incomplete_answer_is_not_verified_access(method: str) -> None:
    client = Client()
    setattr(client, method, lambda **_: {})
    with pytest.raises(IdentityUnavailableError):
        find(client)


def test_disabled_and_unknown_users() -> None:
    assert find(Client(status="DISABLED")).enabled is False
    assert find(Client(client_error("ResourceNotFoundException", ResourceType="USER"))) is None


@pytest.mark.parametrize(
    "client",
    [
        Client(client_error("AccessDeniedException")),
        Client(client_error("ResourceNotFoundException", ResourceType="IDENTITY_STORE")),
        Client(*[client_error("InternalServerException")] * 2),
        Client(answered=1),
    ],
)
def test_a_directory_that_does_not_answer(client: Client) -> None:
    with pytest.raises(IdentityUnavailableError) as failure:
        find(client)
    assert "MARKED" not in str(failure.value)


def test_client_has_timeouts_and_one_attempt(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setenv("AWS_DEFAULT_REGION", "us-east-2")
    config = create_client().meta.config
    assert (config.connect_timeout, config.read_timeout, config.retries["total_max_attempts"]) == (0.5, 1.0, 1)

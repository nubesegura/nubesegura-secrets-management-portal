"""The access table and the live check of groups."""

import pytest
from conftest import GROUP_IDS, Directory

from secrets_portal.application.use_cases.authorize import CACHE_SECONDS, Authorizer
from secrets_portal.domain.access import Access
from secrets_portal.domain.errors import IdentityUnavailableError


class Clock:
    now = 1000.0

    def __call__(self) -> float:
        return self.now


@pytest.mark.parametrize(
    ("user_name", "access"),
    [
        ("sec", Access.SECOPS),
        ("aud", Access.AUDITOR),
        ("both", Access.SECOPS),
        ("dev", Access.NONE),
        ("unknown", Access.NONE),
        ("off", Access.NONE),
        # The directory ignores case; the portal does not.
        ("SEC", Access.NONE),
    ],
)
def test_access_table(directory: Directory, user_name: str, access: Access) -> None:
    directory.disabled.add("off")
    decision = Authorizer(directory, GROUP_IDS, Clock()).decide(user_name)
    assert decision.access == access
    # The ID is known also for a refused user: its attempt is recorded with it.
    assert decision.user_id == (None if user_name in ("unknown", "SEC") else f"user-{user_name}")


def test_a_read_remembers_five_minutes_and_a_change_never(directory: Directory) -> None:
    clock = Clock()
    authorizer = Authorizer(directory, GROUP_IDS, clock)
    assert authorizer.remembered("sec").access == Access.SECOPS
    directory.users["sec"] = []
    assert authorizer.remembered("sec").access == Access.SECOPS
    assert authorizer.decide("sec").access == Access.NONE
    clock.now += CACHE_SECONDS
    assert authorizer.remembered("sec").access == Access.NONE


def test_a_live_refusal_and_a_clock_that_went_back_forget_the_memory(directory: Directory) -> None:
    clock = Clock()
    authorizer = Authorizer(directory, GROUP_IDS, clock)
    authorizer.remembered("sec")
    directory.users["sec"] = []
    authorizer.decide("sec")
    assert authorizer.remembered("sec").access == Access.NONE
    directory.users["sec"] = ["SecOps"]
    clock.now -= 1
    assert authorizer.remembered("sec").access == Access.SECOPS


def test_a_silent_directory_is_not_a_decision(directory: Directory) -> None:
    authorizer = Authorizer(directory, GROUP_IDS, Clock())
    directory.down = True
    with pytest.raises(IdentityUnavailableError):
        authorizer.remembered("sec")
    directory.down = False
    assert authorizer.remembered("sec").access == Access.SECOPS


def test_the_memory_is_bounded(directory: Directory) -> None:
    authorizer = Authorizer(directory, GROUP_IDS, Clock(), max_entries=1)
    for name in ("sec", "aud", "sec"):
        authorizer.remembered(name)
    assert directory.lookups == 3

"""The records of the history: attempts and edits of the register. None has a value, its length or its hash."""

import math
from dataclasses import dataclass
from datetime import date, datetime
from enum import StrEnum

from secrets_portal.domain.causes import Cause, Result


@dataclass(frozen=True)
class Attempt:
    change_id: str
    # In UTC.
    time: datetime
    user_name: str
    sub: str
    user_id: str | None
    # The fields read from `context`; None when they could not be read.
    account: str | None
    environment: str | None
    secret: str | None
    way: str | None
    key_name: str | None
    reason: str | None
    expected_version: str | None
    key_id: str | None
    practice: bool
    # The version of the secret that the attempt stores, if it stores one. An identifier, not data of the value.
    version_id: str | None = None


@dataclass(frozen=True)
class Record:
    attempt: Attempt
    # None until the attempt ends: it is shown as unknown.
    result: Result | None = None
    cause: Cause | None = None
    notice: str | None = None
    # The new next date of the register that this change set, if it moved one.
    next_date: date | None = None


class Action(StrEnum):
    """What an edit does to the register."""

    REGISTER = "register"
    EDIT = "edit"
    # "Already renewed": the change was made outside the portal.
    RENEW = "renew"
    REMOVE = "remove"


@dataclass(frozen=True)
class Edit:
    """An edit of the register that was applied. What does not exist is None."""

    # The ID of the edit, which is also the new version of the entry.
    change_id: str
    # In UTC.
    time: datetime
    user_name: str
    sub: str
    user_id: str | None
    account: str
    environment: str
    secret: str
    name: str
    practice: bool
    # Text: a later version may know more actions than this one.
    action: str
    reason: str | None = None
    period_before: int | None = None
    period_after: int | None = None
    date_before: date | None = None
    date_after: date | None = None


def expires_at(time: datetime) -> int:
    """One calendar year later, in seconds. A 29th of February ends on the 1st of March: never earlier."""
    try:
        later = time.replace(year=time.year + 1)
    except ValueError:
        later = time.replace(year=time.year + 1, month=3, day=1)
    return math.ceil(later.timestamp())

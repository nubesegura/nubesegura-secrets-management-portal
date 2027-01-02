"""The register of renewals: its entries and the rules of each edit. It only keeps dates."""

import re
from collections.abc import Iterable
from dataclasses import dataclass
from datetime import date, datetime, timedelta
from enum import StrEnum
from typing import Any

from secrets_portal.domain import strict_json
from secrets_portal.domain.accounts import ACCOUNTS
from secrets_portal.domain.context import REASON_LENGTH, UUID4, is_text
from secrets_portal.domain.records import Action
from secrets_portal.domain.secrets import is_secret_id

PERIODS = (30, 60, 90, 180, 365)
MAX_AHEAD = timedelta(days=730)
VERSION_LENGTH = 64
_DAY = re.compile(r"[0-9]{4}-[0-9]{2}-[0-9]{2}")
_COMMON = {"edit_id", "action", "account", "secret"}
_FIELDS = {
    Action.REGISTER: _COMMON | {"period_days", "next_date"},
    Action.EDIT: _COMMON | {"version", "period_days", "next_date", "reason"},
    Action.RENEW: _COMMON | {"version", "renewed_on", "reason"},
    Action.REMOVE: _COMMON | {"version", "reason"},
}


@dataclass(frozen=True)
class Entry:
    account: str
    # Name with the suffix of AWS: a secret created again with the same name is another entry.
    secret: str
    name: str
    period_days: int
    next_date: date
    start_day: date
    # A new one at each write: an edit names the one that it saw.
    version: str
    edited_by: str
    edited_at: datetime


def days_left(entry: Entry, today: date) -> int:
    return (entry.next_date - today).days


def next_after(entry: Entry, renewed_on: date) -> date:
    """The next date of an entry that was renewed on that day."""
    return renewed_on + timedelta(days=entry.period_days)


class Status(StrEnum):
    """What happened with the date of the register after a change of a secret."""

    UPDATED = "updated"
    # A newer renewal is registered.
    KEPT = "kept"
    NOT_UPDATED = "not_updated"
    # It is not known whether the secret is registered or whether the date moved.
    NOT_CHECKED = "not_checked"


@dataclass(frozen=True)
class Renewal:
    status: Status
    # The date of the entry, only when the status says which one it is.
    next_date: date | None = None


def ordered(entries: Iterable[Entry]) -> list[Entry]:
    return sorted(entries, key=lambda entry: (entry.next_date, entry.account, entry.secret))


class Code(StrEnum):
    """Why an edit is refused, as the answer names it."""

    BAD_REQUEST = "bad_request"
    DATE_INVALID = "date_invalid"
    REASON_INVALID = "reason_invalid"
    SECRET_NOT_AVAILABLE = "secret_not_available"  # noqa: S105 - a code, not a password
    NOT_CHANGEABLE = "not_changeable"
    ALREADY_REGISTERED = "already_registered"
    CHANGED_MEANWHILE = "changed_meanwhile"
    ACCOUNT_NOT_AVAILABLE = "account_not_available"
    # Nothing was saved.
    NOT_RECORDED = "not_recorded"
    # It may be saved.
    NOT_CONFIRMED = "not_confirmed"


class Refused(Exception):
    def __init__(self, code: Code) -> None:
        super().__init__(code.value)
        self.code = code


@dataclass(frozen=True)
class Request:
    """An edit with a right shape. Its values are checked apart, after looking for a repetition."""

    edit_id: str
    action: Action
    account: str
    secret: str
    version: str | None = None
    period_days: int | None = None
    next_date: str | None = None
    renewed_on: str | None = None
    reason: str | None = None


def _is_day(value: Any) -> bool:
    return isinstance(value, str) and _DAY.fullmatch(value) is not None


def _shape_is_right(values: dict[str, Any], fields: set[str]) -> bool:
    # A missing reason has its own code.
    if not values.keys() <= fields or not fields - {"reason"} <= values.keys():
        return False
    reason = values.get("reason")
    return (
        is_text(values["edit_id"])
        and UUID4.fullmatch(values["edit_id"]) is not None
        and is_text(values["account"])
        and is_text(values["secret"])
        and is_secret_id(values["secret"])
        and (reason is None or is_text(reason))
        and ("version" not in fields or (is_text(values["version"]) and 0 < len(values["version"]) <= VERSION_LENGTH))
        and ("period_days" not in fields or type(values["period_days"]) is int)
        and ("next_date" not in fields or _is_day(values["next_date"]))
        and ("renewed_on" not in fields or _is_day(values["renewed_on"]))
    )


def parse(document: str) -> Request:
    try:
        values = strict_json.load(document)
    except strict_json.NotJsonError:
        values = None
    action = values.get("action") if isinstance(values, dict) else None
    if not isinstance(action, str) or action not in _FIELDS or not _shape_is_right(values, _FIELDS[Action(action)]):
        raise Refused(Code.BAD_REQUEST)
    return Request(**values | {"action": Action(action)})


def _date_is_right(text: str, first: date, last: date) -> bool:
    try:
        day = date.fromisoformat(text)
    except ValueError:
        return False
    return first <= day <= last


def check(request: Request, today: date) -> None:
    """Account, period, date and reason, in this order."""
    if request.account not in ACCOUNTS or (request.period_days is not None and request.period_days not in PERIODS):
        raise Refused(Code.BAD_REQUEST)
    if request.next_date is not None and not _date_is_right(request.next_date, today, today + MAX_AHEAD):
        raise Refused(Code.DATE_INVALID)
    # The first day that a renewal admits is the start day of the entry, which is read later.
    if request.renewed_on is not None and not _date_is_right(request.renewed_on, date.min, today):
        raise Refused(Code.DATE_INVALID)
    if request.action is not Action.REGISTER and len(request.reason or "") not in REASON_LENGTH:
        raise Refused(Code.REASON_INVALID)

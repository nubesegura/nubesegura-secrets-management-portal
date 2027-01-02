"""The rules of the register: days left, order, and the shape and limits of each action."""

import json
from datetime import UTC, date, datetime, timedelta
from typing import Any

import pytest

from secrets_portal.domain.renewals import Code, Entry, Refused, check, days_left, ordered, parse

TODAY = date(2027, 1, 2)
EDIT_ID = "00000000-0000-4000-8000-000000000001"


def request(action: Any = "edit", **changes: Any) -> dict[str, Any]:
    values: dict[str, Any] = {"edit_id": EDIT_ID, "action": action, "account": "develop", "secret": "demo/app-AbCdEf"}
    if action != "register":
        values |= {"version": "v1", "reason": "The vendor moved the date"}
    if action != "remove":
        values |= {"period_days": 90, "next_date": "2027-03-03"}
    values |= changes
    return {name: value for name, value in values.items() if value is not ...}


def code_of(document: str | dict[str, Any], today: date = TODAY) -> Code | None:
    try:
        check(parse(document if isinstance(document, str) else json.dumps(document)), today)
    except Refused as refusal:
        return refusal.code
    return None


def entry(next_date: date, account: str = "develop", secret: str = "a") -> Entry:  # noqa: S107 - a fake name
    edited_at = datetime(2027, 1, 2, tzinfo=UTC)
    return Entry(account, secret, secret, 90, next_date, TODAY, "v1", "demo.user", edited_at)


@pytest.mark.parametrize("days", [-1, 0, 15, 16, 30, 31, 730, 731])
def test_days_left_are_whole_days(days: int) -> None:
    assert days_left(entry(TODAY + timedelta(days=days)), TODAY) == days


def test_order_is_date_account_and_secret() -> None:
    late, early = TODAY + timedelta(days=1), TODAY - timedelta(days=1)
    found = ordered([entry(late), entry(early, "production"), entry(early, "develop", "b"), entry(early)])
    assert [(item.next_date, item.account, item.secret) for item in found] == [
        (early, "develop", "a"),
        (early, "develop", "b"),
        (early, "production", "a"),
        (late, "develop", "a"),
    ]


@pytest.mark.parametrize(
    ("next_date", "today", "code"),
    [
        ("2027-01-01", TODAY, Code.DATE_INVALID),
        ("2027-01-02", TODAY, None),
        # The day changes in UTC: yesterday is no longer accepted.
        ("2027-01-02", date(2027, 1, 3), Code.DATE_INVALID),
        ("2029-01-01", TODAY, None),
        ("2029-01-02", TODAY, Code.DATE_INVALID),
        ("2028-02-29", TODAY, None),
        ("2027-02-29", TODAY, Code.DATE_INVALID),
        ("20270303", TODAY, Code.BAD_REQUEST),
        ("2027-03-03T00:00:00Z", TODAY, Code.BAD_REQUEST),
        (20270303, TODAY, Code.BAD_REQUEST),
    ],
)
def test_the_next_date(next_date: Any, today: date, code: Code | None) -> None:
    assert code_of(request(next_date=next_date), today) == code


@pytest.mark.parametrize(
    ("reason", "code"),
    [
        ("x" * 9, Code.REASON_INVALID),
        ("x" * 10, None),
        ("\U0001f511" * 500, None),
        ("x" * 501, Code.REASON_INVALID),
        (..., Code.REASON_INVALID),
        (None, Code.REASON_INVALID),
        (12345678901, Code.BAD_REQUEST),
        ("\ud800" * 10, Code.BAD_REQUEST),
    ],
)
def test_the_reason(reason: Any, code: Code | None) -> None:
    assert code_of(request("remove", reason=reason)) == code


@pytest.mark.parametrize("period", [30, 60, 90, 180, 365])
def test_the_periods(period: int) -> None:
    assert code_of(request(period_days=period)) is None


@pytest.mark.parametrize(
    "document",
    [
        "",
        "[]",
        "not json",
        '{"action":"remove","action":"remove"}',
        json.dumps(request())[:-1] + ',"reason":"The vendor moved the date"}',
        request("renew"),
        request(action=["edit"]),
        request(period_days=31),
        request(period_days=90.0),
        request(period_days=True),
        request(period_days="90"),
        request(extra="x"),
        request(period_days=...),
        request(version=...),
        request(version=""),
        request("register", version="v1"),
        request("register", reason="The vendor moved the date"),
        request("remove", period_days=90),
        request(edit_id=EDIT_ID.upper().replace("0", "A")),
        request(edit_id="00000000-0000-1000-8000-000000000001"),
        request(account="sandbox"),
        request(account=1),
        request(secret="demo/*"),  # noqa: S106 - a fake name
    ],
)
def test_a_wrong_shape_is_a_bad_request(document: str | dict[str, Any]) -> None:
    assert code_of(document) == Code.BAD_REQUEST


@pytest.mark.parametrize("action", ["register", "edit", "remove"])
def test_each_action_with_its_fields(action: str) -> None:
    assert code_of(request(action)) is None

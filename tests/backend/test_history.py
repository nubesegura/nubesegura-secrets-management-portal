"""Reading the history: filters, months, page marks and what is hidden."""

from dataclasses import replace
from datetime import UTC, datetime
from typing import Any

import pytest
from aws_fakes import Table, client_error
from conftest import Directory, body, environment, event
from test_records import ATTEMPT

from secrets_portal.adapters.outbound.dynamodb_history import DynamoHistory
from secrets_portal.adapters.outbound.dynamodb_records import DynamoRecords
from secrets_portal.application.use_cases.read_history import PAGE_SIZE, ReadHistory
from secrets_portal.config.history import build_history
from secrets_portal.domain.causes import Cause, Result

NOW = datetime(2027, 1, 15, 12, 0, tzinfo=UTC)


class Index(Table):
    """The by-month index over the same items, in small pages."""

    def __init__(self) -> None:
        super().__init__()
        self.queries: list[str] = []

    def query(self, **request: Any) -> dict[str, Any]:
        self._before("query")
        assert (request["IndexName"], request["ScanIndexForward"]) == ("by-month", False)
        values = request["ExpressionAttributeValues"]
        month, before = values[":month"]["S"], values[":before"]["S"]
        self.queries.append(month)
        start = request.get("ExclusiveStartKey", {}).get("offset", 0)
        found = sorted(
            (item for item in self.items.values() if item["month"]["S"] == month and item["time_id"]["S"] < before),
            key=lambda item: item["time_id"]["S"],
            reverse=True,
        )
        page = found[start : start + 20]
        more = {"LastEvaluatedKey": {"offset": start + 20}} if start + 20 < len(found) else {}
        return {"Items": page} | more


def add(table: Index, number: int, time: datetime, result: Result | None = Result.CHANGED, **changes: Any) -> None:
    attempt = replace(ATTEMPT, change_id=f"00000000-0000-4000-8000-{number:012d}", time=time, **changes)
    store = DynamoRecords(table, "table")
    store.create(attempt)
    if result:
        store.complete(attempt.change_id, result, Cause.ALTERED if result is Result.REJECTED else None, time)


def read(table: Index, query: dict[str, str] | None = None, seconds: float = 0.0, user: str = "aud") -> Any:
    ticks = iter(range(1000))
    history = ReadHistory(DynamoHistory(table, "table"), clock=lambda: NOW, monotonic=lambda: next(ticks) * seconds)
    app = build_history(environment(), Directory(aud=["Auditor"], sec=["SecOps"]), history=history)
    return app(event("GET /api/history", f"IdentityCenter_{user}", query=query))


def numbers(response: Any) -> list[int]:
    return [int(record["change_id"][-12:]) for record in body(response)["records"]]


def day(month: int, number: int, year: int = 2026) -> datetime:
    return datetime(year, month, number, 10, 0, tzinfo=UTC)


def test_record_as_the_site_reads_it() -> None:
    table = Index()
    add(table, 1, day(12, 31), None)
    for user in ("aud", "sec"):
        answer = body(read(table, user=user))
        assert answer["next"] is None
        (record,) = answer["records"]
        assert record["secret"] == "demo/app/database-AbCdEf"  # noqa: S105 - a fake name
        assert (record["result"], record["cause"], record["notice"]) == ("unknown", None, "not_confirmed")
        assert record["time"] == "2026-12-31T10:00:00Z"
        assert "user_id" not in record and "sub" not in record


def test_newest_first_through_months_and_pages() -> None:
    table = Index()
    for number in range(1, PAGE_SIZE + 11):
        add(table, number, day(11 if number <= 30 else 12, 1 + number % 28))
    first = read(table)
    assert len(numbers(first)) == PAGE_SIZE
    second = read(table, {"cursor": body(first)["next"]})
    assert body(second)["next"] is None
    assert sorted(numbers(first) + numbers(second)) == list(range(1, PAGE_SIZE + 11))
    times = [record["time"] for record in body(first)["records"] + body(second)["records"]]
    assert times == sorted(times, reverse=True)
    # It does not look further back than the year that records are kept.
    assert len(set(table.queries)) <= 14


def test_a_slow_search_returns_what_it_has_and_how_far_it_looked() -> None:
    table = Index()
    add(table, 1, day(9, 1))
    first = read(table, {"person": "DEMO"}, seconds=5.0)
    assert (numbers(first), body(first)["searched_until"]) == ([], "2027-01-01T00:00:00Z")
    seen, response = [], first
    for _ in range(20):
        if body(response)["next"] is None:
            break
        response = read(table, {"cursor": body(response)["next"]}, seconds=5.0)
        seen += numbers(response)
    assert (seen, body(response)["next"]) == ([1], None)


@pytest.mark.parametrize(
    ("query", "expected"),
    [
        ({}, [3, 2, 1]),
        ({"from": "2026-12-02", "to": "2026-12-02"}, [2]),
        ({"account": "develop"}, [2]),
        ({"secret": "API"}, [3]),
        ({"person": "Other"}, [3]),
        ({"result": "unknown"}, [1]),
        ({"result": "rejected", "account": "production", "person": "other"}, [3]),
        ({"result": "rejected", "account": "develop"}, []),
        ({"to": "9999-12-31", "from": "0001-01-01"}, [3, 2, 1]),
    ],
)
def test_filters_meet_together(query: dict[str, str], expected: list[int]) -> None:
    table = Index()
    add(table, 1, day(12, 1), None)
    add(table, 2, day(12, 2), account="develop")
    add(table, 3, day(12, 3), Result.REJECTED, user_name="other.user", secret="demo/app/api-AbCdEf")  # noqa: S106 - a fake name
    assert numbers(read(table, query)) == expected


def test_a_record_of_a_year_ago_is_hidden() -> None:
    table = Index()
    add(table, 1, datetime(2026, 1, 15, 11, 0, tzinfo=UTC))
    add(table, 2, datetime(2026, 1, 15, 13, 0, tzinfo=UTC))
    assert numbers(read(table)) == [2]


@pytest.mark.parametrize(
    "query",
    [
        {"from": "20261201"},
        {"to": "2026-13-01"},
        {"account": "sandbox"},
        {"result": "ok"},
        {"person": ""},
        {"secret": "x" * 513},
        {"cursor": "not-a-mark"},
        {"cursor": "MjAyNi0xMy0wMVQwMDowMDowMC4wMDBa"},
        {"page": "2"},
    ],
)
def test_hostile_filters(query: dict[str, str]) -> None:
    table = Index()
    response = read(table, query)
    assert (response["statusCode"], body(response)["error"]["code"]) == (400, "bad_request")
    assert not table.queries


@pytest.mark.parametrize(
    ("result", "cause", "secret", "shown"),
    [
        (Result.CHANGED, None, "demo/app-AbCdEf", "demo/app"),
        (Result.UNKNOWN, Cause.NOT_CONFIRMED, "demo/app-AbCdEf", "demo/app"),
        # Typed without the suffix and refused: cutting it would name another secret.
        (Result.REJECTED, Cause.SECRET_NOT_AVAILABLE, "demo/app-server", "demo/app-server"),
        (Result.FAILED, Cause.ACCOUNT_NOT_AVAILABLE, "prod/db-master", "prod/db-master"),
        (None, None, "demo/app-AbCdEf", "demo/app-AbCdEf"),
    ],
)
def test_the_name_is_cut_only_when_it_is_proven(
    result: Result | None, cause: Cause | None, secret: str, shown: str
) -> None:
    table = Index()
    add(table, 1, day(12, 1), None, secret=secret)
    if result:
        DynamoRecords(table, "table").complete(ATTEMPT.change_id[:-1] + "1", result, cause, NOW)
    for text in (shown, secret):
        (record,) = body(read(table, {"secret": text.removesuffix("-AbCdEf")}))["records"]
        assert record["secret"] == shown


@pytest.mark.parametrize(
    ("stored", "shown"),
    [
        ({"result": "postponed", "cause": "altered"}, ("unknown", None)),
        ({"result": "rejected", "cause": "a_new_cause"}, ("rejected", None)),
    ],
)
def test_an_unknown_code_does_not_take_the_history_away(
    stored: dict[str, str], shown: tuple[str, None], capsys: pytest.CaptureFixture[str]
) -> None:
    table = Index()
    add(table, 1, day(12, 1))
    add(table, 2, day(12, 2), None)
    number = f"{ATTEMPT.change_id[:-1]}2"
    table.items[number] |= {name: {"S": value} for name, value in stored.items()}
    response = read(table)
    assert numbers(response) == [2, 1]
    record = body(response)["records"][0]
    assert (record["result"], record["cause"]) == shown
    lines = [line for line in capsys.readouterr().out.splitlines() if "unreadable_record" in line]
    assert lines and all(number in line and "a_new_cause" not in line and "postponed" not in line for line in lines)


@pytest.mark.parametrize("broken", [True, False])
def test_an_error_and_never_an_empty_history(broken: bool) -> None:
    table = Index()
    if broken:
        table.items["x"] = {"change_id": {"S": "x"}, "month": {"S": "2027-01"}, "time_id": {"S": "2027-01-01"}}
    else:
        table.fail["query"] = [client_error("ThrottlingException")]
    response = read(table)
    assert (response["statusCode"], body(response)["error"]["code"]) == (503, "history_not_available")

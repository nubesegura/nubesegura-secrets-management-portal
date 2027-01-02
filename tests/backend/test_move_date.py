"""The date of the register after a change, over the fakes of the change.

Whatever the register does, the answer of the change, its record and its email are the same as without it.
"""

import json
from datetime import UTC, date, datetime, timedelta
from typing import Any

import pytest
from aws_fakes import MARKED, Register, cancelled, client_error
from botocore.exceptions import ReadTimeoutError
from conftest import Directory, body, environment, event
from test_change import CHANGE_ID, DECISIONS, SECRET, Setup, World, silent
from test_renewals import Index

from secrets_portal.adapters.outbound.dynamodb_history import DynamoHistory
from secrets_portal.application.use_cases import change_secret
from secrets_portal.application.use_cases.read_history import ReadHistory
from secrets_portal.config.history import build_history

KEY = ("develop", SECRET)
TODAY = date(2027, 1, 2)


def clock(monkeypatch: pytest.MonkeyPatch, now: datetime) -> None:
    class Clock(datetime):
        @classmethod
        def now(cls, tz: Any = None) -> datetime:  # type: ignore[override]
            return now

    monkeypatch.setattr(change_secret, "datetime", Clock)


@pytest.fixture(autouse=True)
def today(monkeypatch: pytest.MonkeyPatch) -> None:
    clock(monkeypatch, datetime(2027, 1, 2, 9, 12, 30, tzinfo=UTC))


def entry(period: int = 90, start: str = "2026-10-16", version: str = "opened") -> dict[str, Any]:
    texts = {
        "account": "develop",
        "secret": SECRET,
        "name": "demo/app/database",
        "next_date": "2027-01-14",
        "start_day": start,
        "version": version,
        "edited_by": "other",
        "edited_at": "2026-10-16T09:12:00Z",
    }
    return {name: {"S": value} for name, value in texts.items()} | {"period_days": {"N": str(period)}}


@pytest.fixture
def world(directory: Directory, register: Register) -> World:
    """A change function whose secret is registered."""
    made = World(directory)
    register.records = made.table
    register.entries[KEY] = entry()
    return made


def attributes(register: Register) -> dict[str, str]:
    return {name: value.get("S") or value["N"] for name, value in register.entries[KEY].items()}


def changed_as_always(world: World, response: dict[str, Any]) -> Any:
    """The answer, the record and the email of a change, which the register never alters."""
    answer = body(response)
    assert (response["statusCode"], answer["result"], answer["cause"], answer["notice"]) == (
        200,
        "changed",
        None,
        "sent",
    )
    (record,) = world.records()
    assert (record["result"], record["notice"]) == ("changed", "sent")
    assert len(world.topic.sent) == 1 and world.written()
    return answer["renewal"]


def test_a_change_moves_the_date_and_writes_it_in_its_record(world: World, register: Register) -> None:
    renewal = changed_as_always(world, world.post())
    assert renewal == {"status": "updated", "next_date": "2027-04-02"}
    moved = attributes(register)
    assert moved.pop("version") not in ("opened", CHANGE_ID)
    assert moved == {
        "account": "develop",
        "secret": SECRET,
        "name": "demo/app/database",
        "period_days": "90",
        "next_date": "2027-04-02",
        "start_day": "2027-01-02",
        "edited_by": "sec",
        "edited_at": "2027-01-02T09:12:30Z",
    }
    assert world.table.items[CHANGE_ID]["next_date"] == {"S": "2027-04-02"}
    assert len(register.sent) == 1


def test_the_register_is_read_after_the_record_and_the_email(world: World, register: Register) -> None:
    read = register.get_item

    def after_everything(**request: Any) -> dict[str, Any]:
        (record,) = world.records()
        assert (record["result"], record["notice"], len(world.topic.sent)) == ("changed", "sent", 1)
        return read(**request)

    register.get_item = after_everything  # type: ignore[method-assign]
    assert changed_as_always(world, world.post())["status"] == "updated"


def test_a_secret_that_is_not_registered_says_nothing(world: World, register: Register) -> None:
    register.entries.clear()
    assert changed_as_always(world, world.post()) is None
    assert not register.sent


@pytest.mark.parametrize(
    ("setup", "request_changes", "result"),
    [pytest.param(case[1], case[2], case[3], id=case[0]) for case in DECISIONS],
)
def test_only_a_changed_result_touches_the_register(
    world: World, register: Register, setup: Setup, request_changes: dict[str, Any], result: str
) -> None:
    calls: list[str] = []
    read = register.get_item
    register.get_item = lambda **request: calls.append("get") or read(**request)  # type: ignore[method-assign, func-returns-value]
    setup(world)
    renewal = body(world.post(**request_changes))["renewal"]
    if result == "changed":
        assert renewal["status"] == "updated"
    else:
        assert (renewal, calls, register.sent, register.entries[KEY]) == (None, [], [], entry())


def test_a_result_that_is_not_recorded_does_not_move_the_date(world: World, register: Register) -> None:
    world.table.fail["update_item"] = [silent(), silent()]
    answer = body(world.post())
    assert (answer["result"], answer["renewal"], register.sent) == ("unknown", None, [])


def refused() -> Exception:
    return client_error("AccessDeniedException")


def conflicting() -> Exception:
    return cancelled("None", "TransactionConflict")


def server_error() -> Exception:
    error = client_error("InternalServerError")
    error.response["ResponseMetadata"] = {"HTTPStatusCode": 500}  # type: ignore[typeddict-item]
    return error


@pytest.mark.parametrize(
    ("operation", "failures", "status", "sends"),
    [
        ("get", [refused()], "not_checked", 0),
        ("get", [client_error("ResourceNotFoundException")], "not_checked", 0),
        ("get", [silent()], "not_checked", 0),
        ("get", [ValueError(MARKED)], "not_checked", 0),
        ("transact", [refused()], "not_updated", 1),
        ("transact", [client_error("ThrottlingException")], "not_updated", 1),
        ("transact", [cancelled("ThrottlingError", "None")], "not_updated", 1),
        ("transact", [ValueError(MARKED)], "not_checked", 1),
        ("transact", [silent()], "updated", 2),
        ("transact", [server_error()], "updated", 2),
        ("transact", [client_error("TransactionInProgressException")], "updated", 2),
        ("transact", [silent(), silent()], "not_checked", 2),
        ("transact", [silent(), refused()], "not_checked", 2),
        ("transact", [conflicting()], "updated", 2),
        ("transact", [conflicting(), conflicting()], "not_updated", 2),
    ],
)
def test_a_register_that_fails(
    world: World,
    register: Register,
    capsys: pytest.CaptureFixture[str],
    operation: str,
    failures: list[Exception],
    status: str,
    sends: int,
) -> None:
    register.fail[operation] = list(failures)
    renewal = changed_as_always(world, world.post())
    moved = status == "updated"
    assert renewal == {"status": status, "next_date": "2027-04-02" if moved else None}
    assert len(register.sent) == sends
    assert (register.entries[KEY] != entry(), "next_date" in world.table.items[CHANGE_ID]) == (moved, moved)
    logged = capsys.readouterr().out
    lines = [json.loads(line) for line in logged.splitlines()]
    not_moved = [(line["change_id"], line["result"]) for line in lines if line["event"] == "date_not_moved"]
    assert not_moved == ([] if moved else [(CHANGE_ID, status)])
    assert "demo/app" not in logged and MARKED not in logged


def test_an_entry_that_cannot_be_read(world: World, register: Register) -> None:
    del register.entries[KEY]["start_day"]
    assert changed_as_always(world, world.post()) == {"status": "not_checked", "next_date": None}


@pytest.mark.parametrize("unanswered", ["lost", "server"])
def test_a_try_without_answer_is_sent_again_identical(world: World, register: Register, unanswered: str) -> None:
    if unanswered == "lost":
        register.lose["transact"] = 1
    else:
        register.fail["transact"] = [server_error()]
    assert changed_as_always(world, world.post())["status"] == "updated"
    first, second = register.sent
    assert first == second


def spend(world: World, register: Register, operation: str, seconds: float) -> None:
    """The invocation loses `seconds` when the register gets the call."""
    call = getattr(register, operation)

    def slow(**request: Any) -> Any:
        world.seconds -= seconds
        return call(**request)

    setattr(register, operation, slow)


def test_without_seven_seconds_left_the_register_is_not_read(world: World, register: Register) -> None:
    world.seconds = 13.0
    # Enough to change the secret, and 6 seconds for what follows.
    publish = world.topic.publish

    def slow(**request: Any) -> None:
        world.seconds = 6.9
        publish(**request)

    world.topic.publish = slow  # type: ignore[method-assign]
    register.fail["get"] = [AssertionError("read")]
    assert changed_as_always(world, world.post()) == {"status": "not_checked", "next_date": None}
    assert register.fail["get"] and not register.sent


@pytest.mark.parametrize(
    ("operation", "failures", "status", "sends"),
    [
        ("get_item", [], "not_updated", 0),
        # Without an answer and without time to send it again, it may be saved.
        ("transact_write_items", [silent()], "not_checked", 1),
        ("transact_write_items", [conflicting()], "not_updated", 1),
    ],
)
def test_each_call_needs_three_seconds(
    world: World, register: Register, operation: str, failures: list[Exception], status: str, sends: int
) -> None:
    register.fail["transact"] = list(failures)
    spend(world, register, operation, 25.5)
    assert changed_as_always(world, world.post())["status"] == status
    assert len(register.sent) == sends


def between(register: Register, change: Any) -> None:
    """Something happens to the entry between its first read and the write."""
    read = register.get_item

    def then_change(**request: Any) -> dict[str, Any]:
        register.get_item = read  # type: ignore[method-assign]
        found = read(**request)
        change()
        return found

    register.get_item = then_change  # type: ignore[method-assign]


def test_an_edit_in_between_is_not_lost(world: World, register: Register) -> None:
    between(register, lambda: register.entries.update({KEY: entry(period=30, version="edited")}))
    assert changed_as_always(world, world.post()) == {"status": "updated", "next_date": "2027-02-01"}
    assert attributes(register)["period_days"] == "30"


def test_a_removal_in_between_says_nothing(world: World, register: Register) -> None:
    between(register, register.entries.clear)
    assert changed_as_always(world, world.post()) is None
    assert not register.entries and "next_date" not in world.table.items[CHANGE_ID]


def test_a_newer_renewal_in_between_wins(world: World, register: Register) -> None:
    newer = entry(start="2027-01-03", version="newer")
    between(register, lambda: register.entries.update({KEY: newer}))
    assert changed_as_always(world, world.post()) == {"status": "kept", "next_date": "2027-01-14"}
    assert register.entries[KEY] == newer


def test_a_second_read_that_fails_leaves_the_date(world: World, register: Register) -> None:
    between(register, lambda: register.fail.update(get=[silent()]))
    register.fail["transact"] = [conflicting()]
    assert changed_as_always(world, world.post())["status"] == "not_updated"


@pytest.mark.parametrize(
    ("start", "status"), [("2027-01-01", "updated"), ("2027-01-02", "updated"), ("2027-01-03", "kept")]
)
def test_a_later_start_day_wins(world: World, register: Register, start: str, status: str) -> None:
    register.entries[KEY] = entry(start=start)
    assert changed_as_always(world, world.post())["status"] == status


@pytest.mark.parametrize(
    ("now", "period", "next_date"),
    [
        (datetime(2027, 1, 2, 23, 59, 59, 999999, tzinfo=UTC), 30, "2027-02-01"),
        (datetime(2027, 1, 3, 0, 0, tzinfo=UTC), 30, "2027-02-02"),
        (datetime(2028, 2, 28, 12, 0, tzinfo=UTC), 30, "2028-03-29"),
        (datetime(2027, 3, 1, 12, 0, tzinfo=UTC), 365, "2028-02-29"),
        (datetime(2028, 2, 29, 12, 0, tzinfo=UTC), 365, "2029-02-28"),
    ],
)
def test_the_day_of_the_change_is_the_one_of_utc(
    world: World, register: Register, monkeypatch: pytest.MonkeyPatch, now: datetime, period: int, next_date: str
) -> None:
    clock(monkeypatch, now)
    register.entries[KEY] = entry(period=period)
    assert changed_as_always(world, world.post())["next_date"] == next_date
    assert attributes(register)["start_day"] == now.date().isoformat()


def test_the_same_request_again_has_the_date_of_the_record(world: World, register: Register) -> None:
    first = body(world.post())
    register.fail["get"] = [AssertionError("read")]
    # A later day and another entry change nothing of what the record says.
    register.entries[KEY] = entry(start="2027-02-01")
    assert body(world.post()) == first
    assert first["renewal"] == {"status": "updated", "next_date": "2027-04-02"}
    assert (register.fail["get"] != [], len(register.sent), len(world.topic.sent)) == (True, 1, 1)


@pytest.mark.parametrize(
    ("now", "failure", "renewal"),
    [
        (None, None, None),
        (entry(start="2027-01-03"), None, {"status": "kept", "next_date": "2027-01-14"}),
        (entry(start="2027-01-02"), None, {"status": "not_updated", "next_date": None}),
        (entry(), None, {"status": "not_updated", "next_date": None}),
        (entry(), refused(), {"status": "not_checked", "next_date": None}),
        (entry(), ReadTimeoutError(endpoint_url="https://x"), {"status": "not_checked", "next_date": None}),
        (entry(), ValueError(MARKED), {"status": "not_checked", "next_date": None}),
    ],
    ids=["absent", "newer", "same day", "older", "refused", "silent", "unexpected"],
)
def test_the_same_request_again_without_a_date_in_the_record(
    world: World, register: Register, now: dict[str, Any] | None, failure: Exception | None, renewal: Any
) -> None:
    register.fail["transact"] = [refused()]
    first = body(world.post())
    register.entries.clear()
    if now:
        register.entries[KEY] = now
    if failure:
        register.fail["get"] = [failure]
    response = world.post()
    assert (response["statusCode"], body(response)) == (200, first | {"renewal": renewal})
    assert (len(register.sent), len(world.records()), len(world.topic.sent)) == (1, 1, 1)


def test_a_repeat_of_a_result_that_did_not_change_reads_nothing(world: World, register: Register) -> None:
    world.secrets.fail["move"] = [silent(), silent()]
    first = body(world.post())
    register.fail["get"] = [AssertionError("read")]
    assert body(world.post()) == first
    assert (first["result"], first["renewal"], register.fail["get"] != []) == ("unknown", None, True)


def test_a_failed_email_does_not_keep_the_date(world: World, register: Register) -> None:
    world.topic.failure = client_error("InternalError")
    answer = body(world.post())
    assert (answer["notice"], answer["renewal"]["status"]) == ("failed", "updated")


def test_days_left_of_the_moved_entry_are_the_period(world: World, register: Register) -> None:
    next_date = date.fromisoformat(body(world.post())["renewal"]["next_date"])
    assert next_date - TODAY == timedelta(days=90)


@pytest.mark.parametrize(("stored", "shown"), [(None, "2027-04-02"), ("soon", None)], ids=["written", "unreadable"])
def test_the_history_shows_the_new_date_in_the_record_of_the_change(
    world: World, stored: str | None, shown: str | None
) -> None:
    world.post()
    if stored:
        world.table.items[CHANGE_ID]["next_date"] = {"S": stored}
    history = build_history(
        environment(),
        world.directory,
        history=ReadHistory(
            DynamoHistory(Index(world.table), "table"),
            clock=lambda: datetime(2027, 1, 2, 12, 0, tzinfo=UTC),
            monotonic=lambda: 0,
        ),
    )
    world.directory.users["aud"] = ["Auditor"]
    (record,) = body(history(event("GET /api/history", "IdentityCenter_aud")))["records"]
    assert (record["kind"], record["result"], record.get("next_date")) == ("change", "changed", shown)


def test_a_conflict_after_no_answer_and_without_time_is_not_known(
    world: World, register: Register, capsys: pytest.CaptureFixture[str]
) -> None:
    register.fail["transact"] = [silent(), conflicting()]
    send = register.transact_write_items

    def late_on_the_resend(**request: Any) -> None:
        if register.sent:
            world.seconds = 2.5
        send(**request)

    register.transact_write_items = late_on_the_resend  # type: ignore[method-assign]
    assert changed_as_always(world, world.post()) == {"status": "not_checked", "next_date": None}
    assert '"reason": "None,TransactionConflict"' in capsys.readouterr().out

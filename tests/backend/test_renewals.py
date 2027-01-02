"""The two routes of the register and its records, over a fake AWS."""

import json
import subprocess
import sys
from datetime import UTC, datetime, timedelta
from pathlib import Path
from typing import Any

import pytest
from aws_fakes import MARKED, Register, Secrets, Table, Topic, cancelled, client_error
from botocore.exceptions import ReadTimeoutError
from conftest import Directory, Envelope, body, environment, event

from secrets_portal.adapters.outbound.dynamodb_edits import DynamoEdits
from secrets_portal.adapters.outbound.dynamodb_history import DynamoHistory
from secrets_portal.adapters.outbound.dynamodb_records import DynamoRecords
from secrets_portal.adapters.outbound.dynamodb_register import DynamoRegister
from secrets_portal.adapters.outbound.secrets_manager import SecretsAccounts
from secrets_portal.adapters.outbound.sns_notifier import SnsNotifier
from secrets_portal.application.use_cases.read_history import ReadHistory
from secrets_portal.application.use_cases.read_register import MAX_ENTRIES, ReadRegister
from secrets_portal.config.change import build_change
from secrets_portal.config.history import build_history

NOW = datetime(2027, 1, 2, 9, 12, 30, 5000, tzinfo=UTC)
SECRET = "demo/app/database-AbCdEf"  # noqa: S105 - a fake name
NAME = "demo/app/database"
REASON = "The vendor moved the date"


def edit_id(number: int) -> str:
    return f"00000000-0000-4000-8000-{number:012d}"


def silent() -> ReadTimeoutError:
    return ReadTimeoutError(endpoint_url="https://x")


def server_error() -> Exception:
    error = client_error("InternalServerError")
    error.response["ResponseMetadata"] = {"HTTPStatusCode": 500}  # type: ignore[typeddict-item]
    return error


class World:
    """Both functions over one register, one records table and one account."""

    def __init__(self, **settings: str) -> None:
        self.directory = Directory(sec=["SecOps"], aud=["Auditor"], dev=["Developer"], other=["SecOps"])
        self.records = Table()
        self.register = Register(self.records)
        self.secrets, self.topic = Secrets(), Topic()
        self.now = NOW
        self.tick = 0.0
        self.ticks = 0.0
        self.change = build_change(
            environment(**settings),
            self.directory,
            envelope=Envelope(),
            accounts=SecretsAccounts(
                self.secrets, {"develop": "arn:aws:iam::111111111111:role/fake"}, lambda _: self.secrets
            ),
            records=DynamoRecords(self.records, "table"),
            notifier=SnsNotifier(self.topic, "topic"),
            register=DynamoEdits(self.register, "register", "table"),
            clock=lambda: self.now,
        )
        self.history = build_history(
            environment(),
            self.directory,
            history=ReadHistory(
                DynamoHistory(Index(self.records), "table"), clock=lambda: self.now, monotonic=lambda: 0
            ),
            register=ReadRegister(
                DynamoRegister(self.register, "register"), clock=lambda: self.now, monotonic=self.monotonic
            ),
        )

    def monotonic(self) -> float:
        self.ticks += self.tick
        return self.ticks

    def post(self, action: str, number: int = 1, user: str = "sec", raw: str | None = None, **changes: Any) -> Any:
        values: dict[str, Any] = {"edit_id": edit_id(number), "action": action, "account": "develop", "secret": SECRET}
        if action != "register":
            values |= {"version": edit_id(1), "reason": REASON}
        if action == "renew":
            values |= {"renewed_on": "2027-01-02"}
        elif action != "remove":
            values |= {"period_days": 90, "next_date": "2027-01-14"}
        sent = event("POST /api/renewals", f"IdentityCenter_{user}", subject=f"sub-{user}")
        sent["body"] = json.dumps(values | changes) if raw is None else raw
        return self.change(sent)

    def listed(self, user: str = "aud", query: dict[str, str] | None = None) -> Any:
        return self.history(event("GET /api/renewals", f"IdentityCenter_{user}", query=query))

    def past(self, query: dict[str, str] | None = None) -> Any:
        return self.history(event("GET /api/history", "IdentityCenter_aud", query=query))

    def snapshot(self) -> str:
        return repr((self.register.entries, self.records.items))


class Index:
    """The by-month index, whole in one page."""

    def __init__(self, table: Table) -> None:
        self.table = table

    def query(self, **request: Any) -> dict[str, Any]:
        values = request["ExpressionAttributeValues"]
        found = [
            item
            for item in self.table.items.values()
            if item["month"]["S"] == values[":month"]["S"] and item["time_id"]["S"] < values[":before"]["S"]
        ]
        return {"Items": sorted(found, key=lambda item: item["time_id"]["S"], reverse=True)}


def code(response: Any) -> tuple[int, str | None]:
    answer = body(response)
    return response["statusCode"], answer["error"]["code"] if "error" in answer else None


def registered(**settings: str) -> World:
    world = World(**settings)
    assert world.post("register")["statusCode"] == 200
    return world


ENTRY = {
    "account": "develop",
    "account_name": "Develop",
    "environment": "development",
    "secret": SECRET,
    "name": NAME,
    "period_days": 90,
    "next_date": "2027-01-14",
    "days_left": 12,
    "start_day": "2027-01-02",
    "version": edit_id(1),
    "edited_by": "sec",
    "edited_at": "2027-01-02T09:12:30Z",
}


def test_register_saves_the_entry_and_its_record_without_reading_the_value() -> None:
    world = World()
    response = world.post("register")
    assert (response["statusCode"], body(response)) == (200, {"edit_id": edit_id(1), "entry": ENTRY})
    assert world.secrets.calls == ["assume_role", "describe"]
    policy = world.secrets.roles[0]["Policy"]
    assert "DescribeSecret" in policy and "GetSecretValue" not in policy and "PutSecretValue" not in policy
    record = world.records.items[edit_id(1)]
    assert record["kind"] == {"S": "renewal"} and record["practice"] == {"BOOL": False}
    assert (record["period_after"], record["date_after"]) == ({"N": "90"}, {"S": "2027-01-14"})
    assert not {"reason", "period_before", "date_before", "result"} & record.keys()
    for user in ("aud", "sec"):
        assert body(world.listed(user)) == {"today": "2027-01-02", "complete": True, "entries": [ENTRY]}
    assert not world.topic.sent


def test_edit_keeps_the_start_day_and_remove_takes_the_entry_away() -> None:
    world = registered()
    world.now = NOW + timedelta(days=1)
    changed = body(world.post("edit", 2, period_days=60, next_date="2027-03-03"))["entry"]
    assert (changed["start_day"], changed["name"], changed["version"]) == ("2027-01-02", NAME, edit_id(2))
    assert (changed["period_days"], changed["days_left"], changed["edited_at"][:10]) == (60, 59, "2027-01-03")
    assert body(world.listed())["entries"] == [changed]
    record = world.records.items[edit_id(2)]
    assert (record["period_before"], record["date_before"]) == ({"N": "90"}, {"S": "2027-01-14"})
    removed = world.post("remove", 3, version=edit_id(2))
    assert body(removed) == {"edit_id": edit_id(3), "entry": None}
    assert body(world.listed())["entries"] == []
    assert not {"period_after", "date_after"} & world.records.items[edit_id(3)].keys()


@pytest.mark.parametrize(
    ("user", "read", "write"),
    [
        ("sec", (200, None), (200, None)),
        ("aud", (200, None), (403, "no_access")),
        ("dev", (403, "no_access"), (403, "no_access")),
    ],
)
def test_the_access_table(user: str, read: tuple[int, str | None], write: tuple[int, str | None]) -> None:
    world = World()
    assert code(world.listed(user)) == read
    assert code(world.post("register", user=user)) == write
    assert bool(world.register.entries) == (write[0] == 200)


def test_a_silent_directory_saves_nothing_and_an_edit_asks_it_each_time() -> None:
    world = registered()
    before = world.snapshot()
    world.directory.users["sec"] = ["Auditor"]
    assert code(world.post("remove", 2)) == (403, "no_access")
    world.directory.down = True
    assert code(world.post("remove", 2)) == (503, "access_not_verified")
    assert world.snapshot() == before


@pytest.mark.parametrize(
    ("metadata", "failure", "expected"),
    [
        ({"Tags": []}, None, (404, "secret_not_available")),
        ({"DeletedDate": "2026-12-01"}, None, (404, "secret_not_available")),
        ({}, client_error("ResourceNotFoundException"), (404, "secret_not_available")),
        ({"RotationEnabled": True}, None, (409, "not_changeable")),
        ({"OwningService": "rds"}, None, (409, "not_changeable")),
        ({"PrimaryRegion": "us-west-2"}, None, (409, "not_changeable")),
        ({}, silent(), (503, "account_not_available")),
    ],
)
def test_only_an_enabled_changeable_secret_is_registered(
    metadata: dict[str, Any], failure: Exception | None, expected: tuple[int, str]
) -> None:
    world = World()
    world.secrets.metadata.update(metadata)
    if failure:
        world.secrets.fail["describe"] = [failure]
    assert code(world.post("register")) == expected
    assert not world.register.entries and not world.records.items


def test_a_name_without_the_suffix_of_aws_is_not_registered() -> None:
    world = World()
    # AWS also finds a secret by its name alone, and describes it with the full one.
    world.secrets.metadata["ARN"] = f"arn:aws:secretsmanager:us-east-2:111111111111:secret:{SECRET}"
    assert code(world.post("register", secret=NAME)) == (404, "secret_not_available")
    assert not world.register.entries and not world.records.items


def test_a_cancelled_transaction_logs_only_its_reason_codes(capsys: pytest.CaptureFixture[str]) -> None:
    world = registered()
    failure = cancelled("ThrottlingError", "None")
    reasons: Any = failure.response
    reasons["CancellationReasons"][0] |= {"Message": MARKED, "Item": {"name": {"S": MARKED}}}
    world.register.fail["transact"] = [failure]
    assert code(world.post("edit", 2)) == (503, "not_recorded")
    logged = capsys.readouterr().out
    assert '"reason": "ThrottlingError,None"' in logged and MARKED not in logged


def test_an_account_that_is_not_connected_only_admits_remove() -> None:
    world = registered(ACCOUNT_SLUGS="develop")
    item = world.register.entries.pop(("develop", SECRET)) | {"account": {"S": "production"}}
    world.register.entries["production", SECRET] = item
    assert code(world.post("register", 2, account="production")) == (503, "account_not_available")
    assert code(world.post("edit", 2, account="production")) == (503, "account_not_available")
    assert body(world.listed())["entries"][0]["account_name"] == "Production"
    assert world.post("remove", 3, account="production")["statusCode"] == 200
    assert not world.register.entries


@pytest.mark.parametrize(
    ("action", "changes", "expected"),
    [
        ("register", {}, (409, "already_registered")),
        ("edit", {"version": edit_id(9)}, (409, "changed_meanwhile")),
        ("remove", {"version": edit_id(9)}, (409, "changed_meanwhile")),
        ("edit", {"secret": "demo/gone-AbCdEf"}, (409, "changed_meanwhile")),
        ("edit", {"next_date": "2027-01-01"}, (400, "date_invalid")),
        ("edit", {"reason": "short"}, (400, "reason_invalid")),
        ("renew", {"next_date": "2027-02-01"}, (400, "bad_request")),
        ("renew", {"renewed_on": "today"}, (400, "bad_request")),
        ("renew", {"renewed_on": "2026-02-30"}, (400, "date_invalid")),
        ("renew", {"reason": "short"}, (400, "reason_invalid")),
        ("renew", {"version": edit_id(9), "renewed_on": "2026-12-01"}, (409, "changed_meanwhile")),
        ("renew", {"secret": "demo/gone-AbCdEf"}, (409, "changed_meanwhile")),
    ],
)
def test_a_refused_edit_saves_nothing(action: str, changes: dict[str, str], expected: tuple[int, str]) -> None:
    world = registered()
    before = world.snapshot()
    assert code(world.post(action, 2, **changes)) == expected
    assert world.snapshot() == before


def test_two_edits_of_one_version_one_wins() -> None:
    world = registered()
    assert world.post("edit", 2, period_days=30)["statusCode"] == 200
    assert code(world.post("edit", 3, user="other")) == (409, "changed_meanwhile")
    assert len(world.records.items) == 2


@pytest.mark.parametrize("action", ["register", "edit", "remove"])
def test_the_same_request_again_has_the_saved_result(action: str) -> None:
    world = World() if action == "register" else registered()
    number = 1 if action == "register" else 2
    first = body(world.post(action, number))
    saved = world.snapshot()
    # The next day the date of the request is past and the version of the entry is another.
    world.now = NOW + timedelta(days=13)
    again = body(world.post(action, number))
    if first["entry"]:
        first["entry"]["days_left"] = -1
    assert (again, world.snapshot()) == (first, saved)


@pytest.mark.parametrize(
    ("changes", "user"),
    [
        ({"next_date": "2027-02-01"}, "sec"),
        ({"period_days": 30}, "sec"),
        ({"reason": "Another reason of the edit"}, "sec"),
        ({"secret": "demo/other-AbCdEf"}, "sec"),
        ({"account": "production"}, "sec"),
        ({}, "other"),
    ],
)
def test_a_used_edit_id_for_something_else(changes: dict[str, Any], user: str) -> None:
    world = registered()
    assert world.post("edit", 2)["statusCode"] == 200
    saved = world.snapshot()
    assert code(world.post("edit", 2, user, **changes)) == (400, "bad_request")
    assert world.snapshot() == saved


def test_the_id_of_a_change_is_not_an_edit_and_the_other_way() -> None:
    world = registered()
    context = {
        "v": 1,
        "change_id": edit_id(1),
        "user": "sub-sec",
        "account": "develop",
        "secret": SECRET,
        "way": "text",
        "key_name": None,
        "expected_version": "v1",
        "reason": REASON,
        "key_id": "key-1",
    }
    sent = event("POST /api/changes", "IdentityCenter_sec", subject="sub-sec")
    sent["body"] = json.dumps({"context": json.dumps(context), "wrapped_key": "", "iv": "", "ciphertext": "eA=="})
    answer = body(world.change(sent, lambda: 28.0))
    assert (answer["result"], answer["cause"]) == ("rejected", "repeated_id")
    # A context with nothing but what an edit record also has must not pass as its repetition.
    sent["body"] = json.dumps(
        {"context": json.dumps({"change_id": edit_id(1), "account": "develop", "secret": SECRET})}
    )
    assert code(world.change(sent, lambda: 28.0)) == (400, "bad_request")
    change_record = next(key for key, item in world.records.items.items() if "kind" not in item)
    assert code(world.post("remove", raw=None, edit_id=change_record)) == (400, "bad_request")


@pytest.mark.parametrize("failure", ["lost", "server"])
@pytest.mark.parametrize("action", ["register", "edit", "remove"])
def test_a_try_without_answer_is_sent_again_identical(action: str, failure: str) -> None:
    world = World() if action == "register" else registered()
    world.register.sent.clear()
    if failure == "lost":
        world.register.lose["transact"] = 1
    else:
        world.register.fail["transact"] = [server_error()]
    assert world.post(action, 1 if action == "register" else 2)["statusCode"] == 200
    first, second = world.register.sent
    assert first == second
    assert len(world.records.items) == (1 if action == "register" else 2)


def test_each_invocation_has_its_own_token_which_is_not_the_edit_id() -> None:
    world = registered()
    world.post("edit", 2)
    first, second = world.register.tokens
    assert first != second and not {first, second} & {edit_id(1), edit_id(2)}


def conflicting() -> Exception:
    return cancelled("None", "TransactionConflict")


@pytest.mark.parametrize(
    ("failures", "expected"),
    [
        ([conflicting()], (200, None)),
        ([client_error("TransactionInProgressException")], (200, None)),
        ([conflicting(), conflicting()], (503, "not_confirmed")),
        ([silent(), silent()], (503, "not_confirmed")),
        ([client_error("ThrottlingException")], (503, "not_recorded")),
        ([cancelled("ThrottlingError", "None")], (503, "not_recorded")),
        ([conflicting(), client_error("AccessDeniedException")], (503, "not_recorded")),
        ([silent(), client_error("AccessDeniedException")], (503, "not_confirmed")),
        ([server_error(), cancelled("ThrottlingError", "None")], (503, "not_confirmed")),
    ],
)
def test_what_a_failed_transaction_says(failures: list[Exception], expected: tuple[int, str | None]) -> None:
    world = registered()
    world.register.sent.clear()
    world.register.fail["transact"] = list(failures)
    assert code(world.post("edit", 2)) == expected
    assert len(world.register.sent) <= 2
    # Both or neither.
    assert (edit_id(2) in world.records.items) == (expected[0] == 200)
    assert (world.register.entries["develop", SECRET]["version"]["S"] == edit_id(2)) == (expected[0] == 200)


def test_a_first_copy_that_ends_while_the_second_reads_is_answered_as_saved() -> None:
    world = registered()
    first = world.register.get_item

    def overtaken(**request: Any) -> dict[str, Any]:
        world.register.get_item = first  # type: ignore[method-assign]
        assert world.post("remove", 2)["statusCode"] == 200
        return first(**request)

    world.register.get_item = overtaken  # type: ignore[method-assign]
    assert body(world.post("remove", 2)) == {"edit_id": edit_id(2), "entry": None}


@pytest.mark.parametrize(
    ("where", "expected"),
    [
        ("record", "not_confirmed"),
        ("entry", "not_recorded"),
        ("unreadable", "not_recorded"),
        ("repeat", "not_confirmed"),
    ],
)
def test_a_table_that_does_not_answer(where: str, expected: str) -> None:
    world = registered()
    if where == "record":
        world.records.fail["get_item"] = [silent()]
    elif where == "entry":
        world.register.fail["get"] = [silent()]
    elif where == "unreadable":
        del world.register.entries["develop", SECRET]["next_date"]
    else:
        assert world.post("edit", 2)["statusCode"] == 200
        world.register.fail["get"] = [silent()]
    assert code(world.post("edit", 2)) == (503, expected)


def test_a_body_above_four_kilobytes_and_another_route_of_input() -> None:
    world = registered()
    assert code(world.post("edit", 2, raw=" " * 4097)) == (400, "bad_request")
    assert code(world.post("edit", 2, raw="")) == (400, "bad_request")
    assert code(world.listed(query={"account": "develop"})) == (400, "bad_request")


def seed(world: World, count: int) -> None:
    item = world.register.entries["develop", SECRET]
    for number in range(count - 1):
        name = f"demo/{number:05d}-AbCdEf"
        world.register.entries["develop", name] = item | {"secret": {"S": name}}


@pytest.mark.parametrize(
    ("count", "seconds", "shown", "complete"),
    [(MAX_ENTRIES, 0.0, MAX_ENTRIES, True), (MAX_ENTRIES + 1, 0.0, MAX_ENTRIES, False), (2500, 3.0, 1000, False)],
)
def test_a_register_too_long_says_that_it_is_not_complete(
    count: int, seconds: float, shown: int, complete: bool
) -> None:
    world = registered()
    seed(world, count)
    world.tick = seconds
    answer = body(world.listed())
    assert (len(answer["entries"]), answer["complete"]) == (shown, complete)


@pytest.mark.parametrize("broken", ["table", "second page", "entry"])
def test_the_register_is_never_an_empty_list_by_failure(broken: str) -> None:
    world = registered()
    if broken == "entry":
        world.register.entries["develop", SECRET]["period_days"] = {"N": "7"}
    elif broken == "table":
        world.register.fail["scan"] = [client_error("ThrottlingException")]
    else:
        seed(world, 3)
        world.register.page = 2
        first = world.register.scan

        def then_fail(**request: Any) -> dict[str, Any]:
            world.register.fail["scan"] = [silent()] if "ExclusiveStartKey" in request else []
            return first(**request)

        world.register.scan = then_fail  # type: ignore[method-assign]
    assert code(world.listed()) == (503, "renewals_not_available")


def test_the_history_shows_the_edits_and_filters_them_by_type() -> None:
    world = registered()
    world.post("edit", 2, period_days=60, next_date="2027-03-03")
    old = {
        "change_id": {"S": edit_id(7)},
        "month": {"S": "2026-12"},
        "time_id": {"S": f"2026-12-31T10:00:00.000Z#{edit_id(7)}"},
        "time": {"S": "2026-12-31T10:00:00.000Z"},
        "user_name": {"S": "sec"},
        "sub": {"S": "sub-sec"},
        "account": {"S": "develop"},
        "secret": {"S": SECRET},
        "result": {"S": "changed"},
        "practice": {"BOOL": False},
        "expires_at": {"N": "2000000000"},
    }
    world.records.items[edit_id(7)] = old
    records = body(world.past())["records"]
    assert [record["kind"] for record in records] == ["renewal", "renewal", "change"]
    edited = records[0] if records[0]["change_id"] == edit_id(2) else records[1]
    assert edited == {
        "kind": "renewal",
        "change_id": edit_id(2),
        "time": "2027-01-02T09:12:30Z",
        "user_name": "sec",
        "account": "develop",
        "environment": "development",
        "secret": NAME,
        "reason": REASON,
        "way": None,
        "key_name": None,
        "result": None,
        "cause": None,
        "notice": "not_confirmed",
        "practice": False,
        "action": "edit",
        "period_before": 90,
        "period_after": 60,
        "date_before": "2027-01-14",
        "date_after": "2027-03-03",
    }
    assert "action" not in records[2]

    def kinds(query: dict[str, str]) -> list[str]:
        return [record["kind"] for record in body(world.past(query))["records"]]

    assert kinds({"type": "changes"}) == ["change"]
    assert kinds({"type": "renewals"}) == ["renewal", "renewal"]
    assert kinds({"type": "renewals", "person": "SEC", "secret": "database", "account": "develop"}) == ["renewal"] * 2
    assert kinds({"type": "renewals", "from": "2026-12-31", "to": "2026-12-31"}) == []
    assert kinds({"result": "changed"}) == ["change"]
    assert kinds({"result": "unknown"}) == []
    assert kinds({"type": "renewals", "result": "changed"}) == []
    assert code(world.past({"type": "edits"})) == (400, "bad_request")


def test_logs_have_codes_and_identifiers_and_never_a_name_or_a_reason(capsys: pytest.CaptureFixture[str]) -> None:
    world = registered()
    world.post("edit", 2)
    world.post("register", 3)
    world.post("remove", 4, user="aud")
    world.register.fail["transact"] = [client_error("ValidationException", MARKED)]
    world.post("edit", 5, version=edit_id(2))
    world.listed()
    logged = capsys.readouterr().out
    lines = [json.loads(line) for line in logged.splitlines()]
    edits = [line for line in lines if line["event"] == "renewal_edit"]
    assert [(line["change_id"], line["result"]) for line in edits] == [
        (edit_id(1), "saved"),
        (edit_id(2), "saved"),
        (edit_id(3), "already_registered"),
        (edit_id(4), "no_access"),
        (edit_id(5), "not_recorded"),
    ]
    assert all(set(line) <= {"time", "level", "event", "change_id", "result", "sub", "reference"} for line in edits)
    for secret_text in (MARKED, NAME, REASON, "IdentityCenter", "111111111111", '"sec"'):
        assert secret_text not in logged


def test_the_history_function_imports_nothing_that_writes() -> None:
    program = "import sys, secrets_portal.config.history; print(*sys.modules)"
    source = Path(__file__).parents[2] / "src" / "backend"
    done = subprocess.run(  # noqa: S603 - a fixed command
        [sys.executable, "-c", program], env={"PYTHONPATH": str(source)}, capture_output=True, text=True, timeout=60
    )
    assert done.returncode == 0, done.stderr
    assert not {"dynamodb_edits", "edit_register", "secrets_manager", "kms_envelope"} & {
        name.rsplit(".", 1)[-1] for name in done.stdout.split()
    }


# Registered on 2 January and renewed on the 12th.
@pytest.mark.parametrize(
    ("renewed_on", "next_date"),
    [
        ("2027-01-01", None),
        ("2027-01-02", "2027-04-02"),
        ("2027-01-12", "2027-04-12"),
        ("2027-01-13", None),
    ],
    ids=["before the start day", "on the start day", "today", "tomorrow"],
)
def test_already_renewed_from_the_start_day_to_today(renewed_on: str, next_date: str | None) -> None:
    world = registered()
    world.now = NOW + timedelta(days=10)
    before = world.snapshot()
    response = world.post("renew", 2, renewed_on=renewed_on)
    if next_date is None:
        assert code(response) == (400, "date_invalid") and world.snapshot() == before
        return
    entry = body(response)["entry"]
    assert (entry["start_day"], entry["next_date"], entry["period_days"]) == (renewed_on, next_date, 90)
    assert (entry["version"], entry["edited_at"][:10]) == (edit_id(2), "2027-01-12")
    assert body(world.listed())["entries"] == [entry]
    (shown,) = [record for record in body(world.past())["records"] if record["change_id"] == edit_id(2)]
    assert (shown["action"], shown["reason"], shown["period_before"], shown["period_after"]) == (
        "renew",
        REASON,
        90,
        90,
    )
    assert (shown["date_before"], shown["date_after"]) == ("2027-01-14", next_date)
    assert not world.topic.sent


def test_the_same_renewal_again_and_the_same_id_for_another_day() -> None:
    world = registered()
    world.now = NOW + timedelta(days=10)
    first = body(world.post("renew", 2, renewed_on="2027-01-05"))
    saved = world.snapshot()
    assert body(world.post("renew", 2, renewed_on="2027-01-05")) == first
    assert code(world.post("renew", 2, renewed_on="2027-01-06")) == (400, "bad_request")
    assert world.snapshot() == saved


def test_already_renewed_on_a_leap_day() -> None:
    world = World()
    world.now = datetime(2028, 2, 29, 23, 59, 59, tzinfo=UTC)
    assert world.post("register", next_date="2028-03-30", period_days=365)["statusCode"] == 200
    entry = body(world.post("renew", 2, renewed_on="2028-02-29"))["entry"]
    assert (entry["next_date"], entry["days_left"]) == ("2029-02-28", 365)


def test_an_account_that_is_not_connected_does_not_admit_a_renewal() -> None:
    world = registered(ACCOUNT_SLUGS="develop")
    assert code(world.post("renew", 2, account="production")) == (503, "account_not_available")

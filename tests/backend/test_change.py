"""One attempt from the event to the answer, the record and the email, over a fake AWS.

Every case searches the marked value, which is the old value, the new one and part of each SDK error.
"""

import base64
import importlib
import json
from collections.abc import Callable
from types import SimpleNamespace
from typing import Any

import pytest
from aws_fakes import MARKED, Secrets, Table, Topic, client_error
from botocore.exceptions import ReadTimeoutError
from conftest import Directory, Envelope, body, environment, event

from secrets_portal.adapters.outbound.dynamodb_records import DynamoRecords
from secrets_portal.adapters.outbound.secrets_manager import SecretsAccounts, create_secrets_client
from secrets_portal.adapters.outbound.sns_notifier import SnsNotifier
from secrets_portal.config.change import build_change, role_arns
from secrets_portal.config.settings import load_settings

CHANGE_ID = "00000000-0000-4000-8000-000000000001"
SECRET = "demo/app/database-AbCdEf"  # noqa: S105 - a fake name
NEW = f"{MARKED}-new"


def silent() -> ReadTimeoutError:
    return ReadTimeoutError(endpoint_url="https://x")


class World:
    def __init__(self, directory: Directory, value: str | None = None, empty: bool = False) -> None:
        self.directory = directory
        self.secrets = Secrets(None) if empty else Secrets(*([value] if value else []))
        self.table, self.topic = Table(), Topic()
        self.outputs: list[str] = []
        self.logs = ""
        # The remaining time that the context of Lambda reports.
        self.seconds = 28.0
        roles = {"develop": "arn:aws:iam::111111111111:role/fake"}
        self.app = build_change(
            environment(),
            directory,
            envelope=Envelope(),
            accounts=SecretsAccounts(self.secrets, roles, lambda _: self.secrets),
            records=DynamoRecords(self.table, "table"),
            notifier=SnsNotifier(self.topic, "topic"),
        )

    def get(self, route: str, query: dict[str, str] | None, user: str = "sec") -> dict[str, Any]:
        response = self.app(event(route, f"IdentityCenter_{user}", query=query))
        self.outputs.append(response.get("body", ""))
        return response

    def post(
        self, value: str = NEW, login: str = "sec", raw: str | None = None, subject: str = "sub-1", **changes: Any
    ) -> dict[str, Any]:
        context: dict[str, Any] = {
            "v": 1,
            "change_id": CHANGE_ID,
            "user": subject,
            "account": "develop",
            "secret": SECRET,
            "way": "key",
            "key_name": "password",
            "expected_version": "v1",
            "reason": "Monthly change of the demo password",
            "key_id": "key-1",
        } | changes
        if context["way"] != "key":
            context["key_name"] = None
        request = {
            "context": json.dumps(context),
            "wrapped_key": base64.b64encode(bytes(384)).decode(),
            "iv": base64.b64encode(bytes(12)).decode(),
            "ciphertext": base64.b64encode(value.encode()).decode(),
        }
        sent = event("POST /api/changes", f"IdentityCenter_{login}", subject=subject)
        sent["body"] = json.dumps(request) if raw is None else raw
        response = self.app(sent, lambda: self.seconds)
        self.outputs.append(response["body"])
        return response

    def current(self) -> str | None:
        version = self.secrets.stages.get("AWSCURRENT")
        return self.secrets.versions[version] if version else None

    def written(self) -> bool:
        return NEW in (self.current() or "")

    def records(self) -> list[dict[str, str]]:
        return [{name: value.get("S", "") for name, value in item.items()} for item in self.table.items.values()]

    def check_marked(self, capsys: pytest.CaptureFixture[str]) -> None:
        self.logs += capsys.readouterr().out
        everything = self.logs + "".join(self.outputs) + json.dumps([self.table.items, self.topic.sent])
        assert MARKED not in everything


Setup = Callable[[World], None]


def nothing(_: World) -> None:
    pass


def fail(operation: str, *errors: Exception) -> Setup:
    return lambda world: world.secrets.fail.update({operation: list(errors)})


def lose(operation: str) -> Setup:
    return lambda world: world.secrets.lose.update({operation: 1})


def metadata(**values: Any) -> Setup:
    return lambda world: world.secrets.metadata.update(values)


def lost_and_blind(world: World) -> None:
    """The move works, its reply is lost and nothing can be read afterwards."""
    move = world.secrets.update_secret_version_stage

    def moved(**request: Any) -> None:
        world.secrets.fail["describe"] = [silent(), silent(), silent()]
        move(**request)
        raise silent()

    world.secrets.update_secret_version_stage = moved  # type: ignore[method-assign]


def overtaken(world: World) -> None:
    """Another change becomes current between the check and the move."""
    put = world.secrets.put_secret_value

    def put_then_other(**request: Any) -> None:
        put(**request)
        world.secrets.someone_else_writes()

    world.secrets.put_secret_value = put_then_other  # type: ignore[method-assign]


# name, setup, request, status, result, cause, whether the new value is current
DECISIONS: list[tuple[str, Setup, dict[str, Any], str, str | None, bool]] = [
    ("one key", nothing, {}, "changed", None, True),
    ("plain text", nothing, {"way": "text"}, "changed", None, True),
    ("whole JSON", nothing, {"way": "json", "value": f'{{"a":"{NEW}"}}'}, "changed", None, True),
    ("other user in the context", nothing, {"user": "sub-2"}, "rejected", "altered", False),
    ("account outside the list", nothing, {"account": "sandbox"}, "rejected", "secret_not_available", False),
    ("account not connected", nothing, {"account": "production"}, "failed", "account_not_available", False),
    ("secret with a wildcard", nothing, {"secret": "demo/*"}, "rejected", "secret_not_available", False),
    ("other key", nothing, {"key_id": "key-2"}, "rejected", "key_changed", False),
    ("short reason", nothing, {"reason": "short"}, "rejected", "reason_invalid", False),
    ("not a JSON object", nothing, {"way": "json", "value": MARKED}, "rejected", "invalid_json", False),
    ("role refused", fail("assume_role", client_error("AccessDenied")), {}, "failed", "account_not_available", False),
    (
        "describe denied",
        fail("describe", client_error("AccessDeniedException")),
        {},
        "rejected",
        "secret_not_available",
        False,
    ),
    ("describe silent", fail("describe", silent()), {}, "failed", "account_not_available", False),
    ("tag removed", metadata(Tags=[]), {}, "rejected", "secret_not_available", False),
    ("rotates", metadata(RotationEnabled=True), {}, "rejected", "not_changeable", False),
    ("changed before", lambda w: w.secrets.someone_else_writes(), {}, "rejected", "changed_meanwhile", False),
    ("key not found", nothing, {"key_name": "token"}, "rejected", "key_not_found", False),
    (
        "read denied by the key",
        fail("get", client_error("AccessDeniedException", "KMS denied")),
        {},
        "failed",
        "encryption_key_denied",
        False,
    ),
    ("read silent", fail("get", silent()), {}, "failed", "account_not_available", False),
    ("put refused", fail("put", client_error("EncryptionFailure")), {}, "failed", "encryption_key_denied", False),
    ("put silent", fail("put", silent()), {}, "failed", "aws_error", False),
    ("unexpected before", fail("put", ValueError(MARKED)), {}, "failed", "internal_error", False),
    ("move refused", fail("move", client_error("AccessDeniedException")), {}, "failed", "aws_error", False),
    ("move silent once", fail("move", silent()), {}, "changed", None, True),
    ("move silent twice", fail("move", silent(), silent()), {}, "unknown", "not_confirmed", False),
    (
        "move silent, then refused",
        fail("move", silent(), client_error("ThrottlingException")),
        {},
        "unknown",
        "not_confirmed",
        False,
    ),
    ("first reply lost", lose("move"), {}, "changed", None, True),
    (
        "internal error of AWS",
        fail("move", client_error("InternalServiceError"), client_error("InternalServiceError")),
        {},
        "unknown",
        "not_confirmed",
        False,
    ),
    ("reply lost and blind", lost_and_blind, {}, "unknown", "not_confirmed", True),
    ("overtaken", overtaken, {}, "rejected", "changed_meanwhile", False),
    ("unexpected after", fail("move", ValueError(MARKED)), {}, "unknown", "not_confirmed", False),
]


@pytest.mark.parametrize(
    ("setup", "request_changes", "result", "cause", "written"),
    [pytest.param(*case[1:], id=case[0]) for case in DECISIONS],
)
def test_decision_table(
    directory: Directory,
    capsys: pytest.CaptureFixture[str],
    setup: Setup,
    request_changes: dict[str, Any],
    result: str,
    cause: str | None,
    written: bool,
) -> None:
    world = World(directory)
    setup(world)
    response = world.post(**request_changes)
    answer = body(response)
    assert (response["statusCode"], answer["result"], answer["cause"]) == (200, result, cause)
    assert world.written() == written
    (record,) = world.records()
    assert (record["result"], record.get("cause"), record["notice"]) == (result, cause, "sent")
    assert (len(world.topic.sent), answer["notice"]) == (1, "sent")
    world.logs = capsys.readouterr().out
    assert ('"event": "result_unknown"' in world.logs) == (result == "unknown")
    world.check_marked(capsys)


@pytest.mark.parametrize(
    ("setup", "result", "cause"),
    [
        (nothing, "changed", None),
        (lose("put"), "changed", None),
        (fail("put", silent()), "changed", None),
        (fail("put", client_error("AccessDeniedException")), "failed", "aws_error"),
        (fail("put", silent(), silent()), "unknown", "not_confirmed"),
        (lambda w: w.secrets.fail.update(put=[client_error("ResourceExistsException")]), "failed", "aws_error"),
    ],
)
def test_empty_secret(
    directory: Directory, capsys: pytest.CaptureFixture[str], setup: Setup, result: str, cause: str | None
) -> None:
    world = World(directory, empty=True)
    setup(world)
    answer = body(world.post(way="text", expected_version=None))
    assert (answer["result"], answer["cause"]) == (result, cause)
    assert world.written() == (result == "changed")
    world.check_marked(capsys)


def test_two_first_values_and_the_loser_drops_its_label(directory: Directory) -> None:
    world = World(directory, empty=True)
    put = world.secrets.put_secret_value

    def after_another(**request: Any) -> None:
        world.secrets.someone_else_writes()
        put(**request)

    world.secrets.put_secret_value = after_another  # type: ignore[method-assign]
    assert body(world.post(way="text", expected_version=None))["cause"] == "changed_meanwhile"
    assert "SECRETS_PORTAL_PENDING" not in world.secrets.stages


class Slow(Directory):
    """A lookup that takes time of the invocation."""

    def __init__(self, world: list[World], seconds: float) -> None:
        super().__init__(sec=["SecOps"])
        self.world, self.seconds = world, seconds

    def find_user(self, user_name: str, group_ids: Any) -> Any:
        self.world[0].seconds -= self.seconds
        return super().find_user(user_name, group_ids)


def spend(world: World, operation: str, seconds: float) -> None:
    """The invocation loses `seconds` when the operation is called."""
    call = getattr(world.secrets, operation)

    def slow(*args: Any, **kwargs: Any) -> Any:
        world.seconds -= seconds
        return call(*args, **kwargs)

    setattr(world.secrets, operation, slow)


@pytest.mark.parametrize(
    ("operation", "seconds", "cause", "puts"),
    [
        # 6 s in the directory and 12 before the write leave 10 of the 28.
        ("assume_role", 12.0, "no_time", 0),
        # Enough to store the version, not to move the label.
        ("put_secret_value", 12.0, "no_time", 1),
    ],
)
def test_too_little_time_and_the_write_or_the_move_does_not_start(
    operation: str, seconds: float, cause: str, puts: int
) -> None:
    worlds: list[World] = []
    worlds.append(World(Slow(worlds, 6.0)))
    world = worlds[0]
    spend(world, operation, seconds)
    answer = body(world.post())
    assert (answer["result"], answer["cause"]) == ("failed", cause)
    assert (world.secrets.calls.count("put"), world.secrets.calls.count("move"), world.written()) == (puts, 0, False)


def test_without_time_to_repeat_the_doubt_stays(directory: Directory) -> None:
    world = World(directory)
    world.secrets.fail["move"] = [silent()]
    spend(world, "update_secret_version_stage", 15.0)
    answer = body(world.post())
    assert (answer["result"], answer["cause"]) == ("unknown", "not_confirmed")
    assert world.secrets.calls.count("move") == 1
    assert len(world.topic.sent) == 1


def test_the_handler_takes_the_time_from_lambda(directory: Directory, monkeypatch: pytest.MonkeyPatch) -> None:
    for name, value in environment().items():
        monkeypatch.setenv(name, value)
    handler = importlib.import_module("services.change.handler")
    seen: list[float] = []

    def app(_: Any, time_left: Callable[[], float]) -> dict[str, Any]:
        seen.append(time_left())
        return {}

    monkeypatch.setattr(handler, "_app", app)
    handler.lambda_handler({}, SimpleNamespace(get_remaining_time_in_millis=lambda: 9_500))
    assert seen == [9.5]


@pytest.mark.parametrize(("down", "removed"), [(True, False), (False, True)])
def test_a_refused_repeat_gets_what_happened(directory: Directory, down: bool, removed: bool) -> None:
    world = World(directory)
    first = body(world.post())
    directory.down = down
    if removed:
        directory.users["sec"] = []
    response = world.post()
    assert (response["statusCode"], body(response)) == (200, first)
    assert (len(world.records()), len(world.topic.sent)) == (1, 1)


def test_a_change_that_was_made_and_followed_by_another(directory: Directory) -> None:
    world = World(directory)
    move = world.secrets.update_secret_version_stage

    def moved_then_other(**request: Any) -> None:
        move(**request)
        world.secrets.someone_else_writes()
        raise silent()

    world.secrets.update_secret_version_stage = moved_then_other  # type: ignore[method-assign]
    assert body(world.post())["result"] == "changed"


def test_one_slow_read_does_not_leave_a_doubt(directory: Directory) -> None:
    world = World(directory)
    move = world.secrets.update_secret_version_stage

    def lost(**request: Any) -> None:
        move(**request)
        world.secrets.fail["describe"] = [silent()]
        raise silent()

    world.secrets.update_secret_version_stage = lost  # type: ignore[method-assign]
    assert body(world.post())["result"] == "changed"


@pytest.mark.parametrize(
    "difference",
    [
        {"account": "production"},
        {"secret": "demo/app/api-AbCdEf"},
        {"way": "text"},
        {"key_name": "port"},
        {"reason": "Another reason for this number"},
        {"expected_version": "v2"},
        {"key_id": "key-2"},
        {"subject": "sub-2", "login": "both"},
    ],
    ids=lambda difference: next(iter(difference)),
)
def test_another_context_or_person_is_not_a_repeat(directory: Directory, difference: dict[str, str]) -> None:
    world = World(directory)
    world.post()
    other = body(world.post(**difference))
    assert (other["result"], other["cause"]) == ("rejected", "repeated_id")
    assert len(world.records()) == 2


def test_only_the_exact_secret_of_the_context(directory: Directory, capsys: pytest.CaptureFixture[str]) -> None:
    world = World(directory)
    describe = world.secrets.describe_secret
    # AWS also resolves a name without its suffix.
    world.secrets.describe_secret = lambda SecretId: describe(SecretId + "-AbCdEf")  # type: ignore[method-assign]
    name = "demo/app/database"
    assert body(world.post(secret=name))["cause"] == "secret_not_available"
    assert "put" not in world.secrets.calls
    response = world.get("GET /api/secret", {"account": "develop", "secret": "demo/app/database"})
    assert response["statusCode"] == 404


def test_the_writing_client_makes_one_attempt() -> None:
    client = create_secrets_client({"AccessKeyId": "a", "SecretAccessKey": "b", "SessionToken": "c"})
    assert client.meta.config.retries["total_max_attempts"] == 1


@pytest.mark.parametrize(
    ("user", "raw", "down", "status", "code", "cause"),
    [
        ("aud", None, False, 403, "no_access", "not_allowed"),
        ("off", None, False, 403, "no_access", "not_allowed"),
        ("sec", None, True, 503, "access_not_verified", "access_not_verified"),
        ("sec", "not json", False, 400, "bad_request", "bad_request"),
        ("sec", '{"context":"{}","extra":1}', False, 400, "bad_request", "bad_request"),
        ("sec", "x" * 100_001, False, 413, "too_large", "too_large"),
    ],
)
def test_refused_before_it_is_read(
    directory: Directory,
    capsys: pytest.CaptureFixture[str],
    user: str,
    raw: str | None,
    down: bool,
    status: int,
    code: str,
    cause: str,
) -> None:
    world = World(directory)
    directory.disabled.add("off")
    directory.down = down
    response = world.post(login=user, raw=raw)
    assert (response["statusCode"], body(response)["error"]["code"]) == (status, code)
    (record,) = world.records()
    assert (record["result"], record["cause"], record["user_name"]) == ("rejected", cause, user)
    # The ID of the refused user, when the directory could give it.
    assert record.get("user_id") == (None if down else f"user-{user}")
    assert len(world.topic.sent) == 1
    assert not world.secrets.calls
    world.check_marked(capsys)


@pytest.mark.parametrize(("user", "raw"), [("sec", None), ("aud", None), ("sec", "not json")])
def test_without_a_record_nothing_is_written(
    directory: Directory, capsys: pytest.CaptureFixture[str], user: str, raw: str | None
) -> None:
    world = World(directory)
    world.table.fail["put_item"] = [client_error("InternalServerError")]
    response = world.post(login=user, raw=raw)
    assert (response["statusCode"], body(response)["error"]["code"]) == (503, "not_recorded")
    assert not world.secrets.calls
    assert len(world.topic.sent) == 1
    logs = capsys.readouterr().out
    assert '"event": "record_not_written"' in logs
    world.logs = logs
    world.check_marked(capsys)


def test_a_result_that_cannot_be_recorded_is_unknown(directory: Directory, capsys: pytest.CaptureFixture[str]) -> None:
    world = World(directory)
    world.table.fail["update_item"] = [silent(), silent()]
    answer = body(world.post())
    assert (answer["result"], answer["cause"]) == ("unknown", "result_not_recorded")
    logs = capsys.readouterr().out
    assert '"event": "record_not_written"' in logs
    assert '"event": "result_unknown"' in logs
    assert world.topic.sent[0]["Subject"].startswith("[Secrets portal] Unknown")
    world.logs = logs
    world.check_marked(capsys)


def test_a_lost_reply_of_the_record_counts_as_done(directory: Directory) -> None:
    world = World(directory)
    world.table.lose["update_item"] = 1
    assert body(world.post())["result"] == "changed"


def test_a_notice_that_fails_keeps_the_result(directory: Directory, capsys: pytest.CaptureFixture[str]) -> None:
    world = World(directory)
    world.topic.failure = client_error("InternalError")
    answer = body(world.post())
    assert (answer["result"], answer["notice"]) == ("changed", "failed")
    assert world.records()[0]["notice"] == "failed"
    logs = capsys.readouterr().out
    assert '"event": "notice_failed"' in logs
    world.logs = logs
    world.check_marked(capsys)


def test_repeated_requests(directory: Directory, capsys: pytest.CaptureFixture[str]) -> None:
    world = World(directory)
    first = body(world.post())
    calls, emails = len(world.secrets.calls), len(world.topic.sent)
    assert body(world.post()) == first
    assert (len(world.secrets.calls), len(world.topic.sent), len(world.records())) == (calls, emails, 1)
    other = body(world.post(reason="Another reason for this number"))
    assert (other["result"], other["cause"]) == ("rejected", "repeated_id")
    assert other["change_id"] != CHANGE_ID
    assert len(world.records()) == 2
    # A refused person with the same number gets its own record, not the stored answer.
    assert world.post(login="aud", subject="sub-2")["statusCode"] == 403
    assert len(world.records()) == 3
    # The first copy is still running.
    del world.table.items[CHANGE_ID]["result"]
    again = body(world.post())
    assert (again["result"], again["cause"]) == ("unknown", "in_progress")
    # The stored record cannot be read: the first copy may have changed the secret.
    world.table.fail["get_item"] = [silent()]
    assert body(world.post())["cause"] == "not_confirmed"
    world.check_marked(capsys)


def test_session_is_limited_to_the_person_and_the_secret(directory: Directory) -> None:
    world = World(directory)
    world.post()
    world.secrets.stages["AWSCURRENT"] = "v1"
    world.post(way="text", change_id="00000000-0000-4000-8000-000000000002")
    one_key, text = world.secrets.roles
    assert (one_key["SourceIdentity"], one_key["RoleSessionName"]) == ("user-sec", f"sp-{CHANGE_ID}")
    assert one_key["DurationSeconds"] == 900
    arn = f"arn:aws:secretsmanager:us-east-2:111111111111:secret:{SECRET}"
    writes = [f"secretsmanager:{action}" for action in ("DescribeSecret", "PutSecretValue", "UpdateSecretVersionStage")]
    own_key = {
        "Effect": "Allow",
        "Action": ["kms:Decrypt", "kms:GenerateDataKey"],
        "Resource": "arn:aws:kms:us-east-2:111111111111:key/*",
        "Condition": {"StringEquals": {"kms:ViaService": "secretsmanager.us-east-2.amazonaws.com"}},
    }
    for session, actions in ((one_key, [*writes, "secretsmanager:GetSecretValue"]), (text, writes)):
        assert json.loads(session["Policy"]) == {
            "Version": "2012-10-17",
            "Statement": [{"Effect": "Allow", "Action": actions, "Resource": arn}, own_key],
        }
    assert world.table.items[CHANGE_ID]["version_id"]["S"] in world.secrets.versions


@pytest.mark.parametrize("label", ["AWSCURRENT", "AWSPREVIOUS"])
@pytest.mark.parametrize("sent", ["stored", "other"])
def test_the_number_of_the_request_never_names_a_version(directory: Directory, label: str, sent: str) -> None:
    world = World(directory)
    world.secrets.versions = {CHANGE_ID: "stored", "v1": "stored"}
    world.secrets.stages = {"AWSCURRENT": "v1", label: CHANGE_ID}
    current = world.secrets.stages["AWSCURRENT"]
    answer = body(world.post(sent, way="text", expected_version=current))
    assert (answer["result"], answer["cause"]) == ("changed", None)
    stored = world.table.items[CHANGE_ID]["version_id"]["S"]
    assert stored != CHANGE_ID and world.secrets.stages["AWSCURRENT"] == stored


def test_a_version_that_may_have_been_current_leaves_a_doubt(directory: Directory) -> None:
    world = World(directory)
    move = world.secrets.update_secret_version_stage

    def moved_then_two_others(**request: Any) -> None:
        move(**request)
        world.secrets.someone_else_writes()
        world.secrets.someone_else_writes()
        raise silent()

    world.secrets.update_secret_version_stage = moved_then_two_others  # type: ignore[method-assign]
    answer = body(world.post())
    assert (answer["result"], answer["cause"]) == ("unknown", "not_confirmed")


def test_a_repeated_first_value_without_answer_leaves_a_doubt(directory: Directory) -> None:
    world = World(directory, empty=True)
    put = world.secrets.put_secret_value
    world.secrets.fail["put"] = [silent()]

    def stored_then_two_others(**request: Any) -> None:
        put(**request)
        world.secrets.someone_else_writes()
        world.secrets.someone_else_writes()
        raise silent()

    def first_lost(**request: Any) -> None:
        world.secrets.put_secret_value = stored_then_two_others  # type: ignore[method-assign]
        put(**request)

    world.secrets.put_secret_value = first_lost  # type: ignore[method-assign]
    assert body(world.post(way="text", expected_version=None))["result"] == "unknown"


def test_a_key_name_over_the_limit_is_refused(directory: Directory) -> None:
    world = World(directory)
    assert body(world.post(key_name="k" * 513))["cause"] == "bad_request"
    assert not world.written()


def test_the_role_of_each_connected_account() -> None:
    accounts = role_arns(load_settings(environment(), enters_accounts=True))
    assert accounts["production"] == "arn:aws:iam::222222222222:role/iamr-useast2-accounts-secretswriter-org"
    practice = environment(MODE="practice", ACCOUNT_SLUGS="practice")
    assert role_arns(load_settings(practice, enters_accounts=True)) == {
        "practice": "arn:aws:iam::333333333333:role/iamr-useast2-secretsportal-practice-org"
    }

"""Records written once and the email of each attempt."""

import logging
from dataclasses import replace
from datetime import UTC, datetime
from typing import Any

import pytest
from aws_fakes import Table
from botocore.exceptions import ClientError, ReadTimeoutError

from secrets_portal.adapters.outbound import dynamodb_edits, dynamodb_records, sns_notifier
from secrets_portal.application.ports.records import RecordUnavailableError
from secrets_portal.domain.causes import Cause, Result
from secrets_portal.domain.notice import notice_of
from secrets_portal.domain.records import Attempt, expires_at

ATTEMPT = Attempt(
    change_id="00000000-0000-4000-8000-000000000001",
    time=datetime(2026, 12, 31, 15, 4, 5, 123000, tzinfo=UTC),
    user_name="demo.user",
    sub="sub-1",
    user_id="user-1",
    account="production",
    environment="production",
    secret="demo/app/database-AbCdEf",  # noqa: S106 - a fake name
    way="key",
    key_name="password",
    reason="Monthly change of the demo password",
    expected_version="version-1",
    key_id="key-1",
    practice=False,
)


def test_created_once_and_completed_once() -> None:
    table = Table()
    store = dynamodb_records.DynamoRecords(table, "table")
    assert store.create(ATTEMPT)
    assert not store.create(replace(ATTEMPT, user_name="other"))
    pending = store.get(ATTEMPT.change_id)
    assert pending is not None
    assert (pending.attempt, pending.result, pending.cause, pending.notice) == (ATTEMPT, None, None, None)
    assert store.complete(ATTEMPT.change_id, Result.REJECTED, Cause.TOO_LARGE, ATTEMPT.time)
    assert not store.complete(ATTEMPT.change_id, Result.CHANGED, None, ATTEMPT.time)
    store.mark_notice(ATTEMPT.change_id, sent=False)
    done = store.get(ATTEMPT.change_id)
    assert done is not None
    assert (done.result, done.cause, done.notice) == (Result.REJECTED, Cause.TOO_LARGE, "failed")
    assert store.get("unknown") is None
    item = table.items[ATTEMPT.change_id]
    assert (item["month"]["S"], item["time_id"]["S"]) == ("2026-12", f"2026-12-31T15:04:05.123Z#{ATTEMPT.change_id}")


def test_fields_that_could_not_be_read_are_left_out() -> None:
    table = Table()
    unread = dict.fromkeys(
        ["user_id", "account", "environment", "secret", "way", "key_name", "reason", "expected_version", "key_id"]
    )
    empty = replace(ATTEMPT, **unread)  # type: ignore[arg-type]
    store = dynamodb_records.DynamoRecords(table, "table")
    assert store.create(empty)
    assert not {*unread, "result"} & table.items[ATTEMPT.change_id].keys()
    stored = store.get(ATTEMPT.change_id)
    assert stored is not None
    assert stored.attempt == empty


@pytest.mark.parametrize(
    ("start", "end"),
    [
        (datetime(2026, 12, 31, 15, 0, tzinfo=UTC), datetime(2027, 12, 31, 15, 0, tzinfo=UTC)),
        # Never before one year: the day after the 28th of February.
        (datetime(2028, 2, 29, 15, 0, tzinfo=UTC), datetime(2029, 3, 1, 15, 0, tzinfo=UTC)),
    ],
)
def test_expiry_is_one_calendar_year(start: datetime, end: datetime) -> None:
    assert expires_at(start) == int(end.timestamp())


@pytest.mark.parametrize("failure", [ReadTimeoutError(endpoint_url="https://x"), ClientError({}, "Write")])
def test_a_store_that_does_not_answer(failure: Exception) -> None:
    store = dynamodb_records.DynamoRecords(Table(failure), "table")
    calls = (
        lambda: store.create(ATTEMPT),
        lambda: store.complete(ATTEMPT.change_id, Result.CHANGED, None, ATTEMPT.time),
        lambda: store.get(ATTEMPT.change_id),
        lambda: store.mark_notice(ATTEMPT.change_id, sent=True),
    )
    for call in calls:
        with pytest.raises(RecordUnavailableError):
            call()


def test_email_has_who_when_what_and_no_reason() -> None:
    notice = notice_of(ATTEMPT, Result.CHANGED)
    assert notice.subject == "[Secrets portal] Changed - Production"
    for part in ("demo.user", "2026-12-31 15:04:05 UTC", "demo/app/database-AbCdEf", "Changed", ATTEMPT.change_id):
        assert part in notice.body
    assert str(ATTEMPT.reason) not in notice.body
    assert "password" not in notice.body


def test_email_of_practice_and_of_hostile_text() -> None:
    assert notice_of(replace(ATTEMPT, practice=True, account=None), Result.REJECTED).subject.endswith("- Practice")
    hostile = replace(ATTEMPT, account="MARKED", secret="a\nResult: Changed " + "x" * 5000)
    notice = notice_of(hostile, Result.REJECTED)
    assert notice.subject.endswith("- Unknown account")
    assert "MARKED" not in notice.body
    assert "\nResult: Changed" not in notice.body
    assert len(notice.body) < 1000


def test_publish_reports_only_whether_it_was_accepted(caplog: pytest.LogCaptureFixture) -> None:
    class Sns:
        failure: Exception | None = None
        sent: dict[str, Any]

        def publish(self, **request: Any) -> None:
            if self.failure:
                raise self.failure
            self.sent = request

    client = Sns()
    notifier = sns_notifier.SnsNotifier(client, "topic-arn")
    assert notifier.send(notice_of(ATTEMPT, Result.CHANGED))
    assert client.sent["TopicArn"] == "topic-arn"
    client.failure = ReadTimeoutError(endpoint_url="https://x")
    # The handler of the package does not pass records to the root; listen to its logger.
    logging.getLogger("secrets_portal.notice").addHandler(caplog.handler)
    try:
        assert not notifier.send(notice_of(ATTEMPT, Result.CHANGED))
    finally:
        logging.getLogger("secrets_portal.notice").removeHandler(caplog.handler)
    # The alarm filters this exact name.
    assert [record.getMessage() for record in caplog.records][:1] == ["notice_failed"]


@pytest.mark.parametrize(
    "create", [dynamodb_records.create_client, dynamodb_edits.create_client, sns_notifier.create_client]
)
def test_writes_have_one_attempt(create: Any, monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setenv("AWS_DEFAULT_REGION", "us-east-2")
    config = create().meta.config
    assert (config.connect_timeout, config.read_timeout, config.retries["total_max_attempts"]) == (0.5, 1.5, 1)

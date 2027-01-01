"""The records table: create once, complete once."""

import logging
from collections.abc import Callable
from datetime import UTC, datetime
from enum import StrEnum
from typing import Any

from botocore.exceptions import BotoCoreError, ClientError

from secrets_portal.adapters.outbound import clients
from secrets_portal.application.ports.records import RecordUnavailableError
from secrets_portal.domain.causes import Cause, Result
from secrets_portal.domain.records import Attempt, Record, expires_at

# Attributes of an attempt that are left out when they could not be read.
_OPTIONAL = (
    "user_id",
    "account",
    "environment",
    "secret",
    "way",
    "key_name",
    "reason",
    "expected_version",
    "key_id",
    "version_id",
)
_CONFLICT = "ConditionalCheckFailedException"

_log = logging.getLogger("secrets_portal.records")


def create_client() -> Any:
    return clients.client("dynamodb")


def _stamp(time: datetime) -> str:
    return time.astimezone(UTC).isoformat(timespec="milliseconds").replace("+00:00", "Z")


def _item(attempt: Attempt) -> dict[str, Any]:
    time = _stamp(attempt.time)
    texts = {
        "change_id": attempt.change_id,
        "month": time[:7],
        "time_id": f"{time}#{attempt.change_id}",
        "time": time,
        "user_name": attempt.user_name,
        "sub": attempt.sub,
        **{name: value for name in _OPTIONAL if (value := getattr(attempt, name)) is not None},
    }
    item: dict[str, Any] = {name: {"S": value} for name, value in texts.items()}
    item["practice"] = {"BOOL": attempt.practice}
    item["expires_at"] = {"N": str(expires_at(attempt.time))}
    return item


def _known[Code: StrEnum](codes: type[Code], texts: dict[str, str], name: str) -> Code | None:
    """A code that this version does not know, for example after a rollback, is read as absent."""
    try:
        return codes(texts[name]) if name in texts else None
    except ValueError:
        log_unreadable(texts["change_id"])
        return None


def log_unreadable(change_id: str | None) -> None:
    _log.error("unreadable_record", extra={"change_id": change_id})


def record_of(item: dict[str, Any]) -> Record:
    texts = {name: value["S"] for name, value in item.items() if "S" in value}
    attempt = Attempt(
        change_id=texts["change_id"],
        time=datetime.fromisoformat(texts["time"]),
        user_name=texts["user_name"],
        sub=texts["sub"],
        practice=item["practice"]["BOOL"],
        **{name: texts.get(name) for name in _OPTIONAL},
    )
    result = _known(Result, texts, "result")
    # A cause says nothing without its result.
    cause = _known(Cause, texts, "cause") if result else None
    return Record(attempt, result, cause, texts.get("notice"))


class DynamoRecords:
    def __init__(self, client: Any, table: str) -> None:
        self._client = client
        self._table = table

    def create(self, attempt: Attempt) -> bool:
        return self._write(
            self._client.put_item, Item=_item(attempt), ConditionExpression="attribute_not_exists(change_id)"
        )

    def get(self, change_id: str) -> Record | None:
        try:
            answer = self._client.get_item(
                TableName=self._table, Key={"change_id": {"S": change_id}}, ConsistentRead=True
            )
        except (BotoCoreError, ClientError) as error:
            raise unavailable(error) from error
        return record_of(answer["Item"]) if "Item" in answer else None

    def complete(self, change_id: str, result: Result, cause: Cause | None, finished_at: datetime) -> bool:
        values = {"result": result.value, "finished_at": _stamp(finished_at)}
        if cause:
            values["cause"] = cause.value
        return self._update(change_id, values, "attribute_exists(change_id) AND attribute_not_exists(#result)")

    def mark_notice(self, change_id: str, *, sent: bool) -> None:
        self._update(change_id, {"notice": "sent" if sent else "failed"}, "attribute_exists(change_id)")

    def _update(self, change_id: str, values: dict[str, str], condition: str) -> bool:
        # Every name goes by alias: some of them are reserved words of DynamoDB.
        names = {f"#{name}": name for name in values}
        return self._write(
            self._client.update_item,
            Key={"change_id": {"S": change_id}},
            UpdateExpression="SET " + ", ".join(f"#{name} = :{name}" for name in values),
            ConditionExpression=condition,
            ExpressionAttributeNames=names,
            ExpressionAttributeValues={f":{name}": {"S": value} for name, value in values.items()},
        )

    def _write(self, operation: Callable[..., Any], **request: Any) -> bool:
        """False when the condition does not hold."""
        try:
            operation(TableName=self._table, **request)
        except ClientError as error:
            if clients.code_of(error) == _CONFLICT:
                return False
            raise unavailable(error) from error
        except BotoCoreError as error:
            raise unavailable(error) from error
        return True


def unavailable(error: BotoCoreError | ClientError) -> RecordUnavailableError:
    code = clients.code_of(error)
    _log.error("record_store_failed", extra={"error": code})
    return RecordUnavailableError(code)

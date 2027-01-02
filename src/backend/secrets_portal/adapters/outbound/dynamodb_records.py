"""The records table: create once, complete once. The records of edits are written with their entry, elsewhere."""

import logging
from collections.abc import Callable
from datetime import UTC, date, datetime
from enum import StrEnum
from typing import Any

from botocore.exceptions import BotoCoreError, ClientError

from secrets_portal.adapters.outbound import clients
from secrets_portal.application.ports.records import RecordUnavailableError
from secrets_portal.domain.causes import Cause, Result
from secrets_portal.domain.records import Attempt, Edit, Record, expires_at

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
_RENEWAL = "renewal"

_log = logging.getLogger("secrets_portal.records")


def create_client() -> Any:
    return clients.client("dynamodb")


def _stamp(time: datetime) -> str:
    return time.astimezone(UTC).isoformat(timespec="milliseconds").replace("+00:00", "Z")


def _common(record: Attempt | Edit) -> dict[str, str]:
    """What the index and the readers of every record need."""
    time = _stamp(record.time)
    return {
        "change_id": record.change_id,
        "month": time[:7],
        "time_id": f"{time}#{record.change_id}",
        "time": time,
        "user_name": record.user_name,
        "sub": record.sub,
    }


def _typed(record: Attempt | Edit, texts: dict[str, str]) -> dict[str, Any]:
    item: dict[str, Any] = {name: {"S": value} for name, value in texts.items()}
    item["practice"] = {"BOOL": record.practice}
    item["expires_at"] = {"N": str(expires_at(record.time))}
    return item


def _item(attempt: Attempt) -> dict[str, Any]:
    present = {name: value for name in _OPTIONAL if (value := getattr(attempt, name)) is not None}
    return _typed(attempt, _common(attempt) | present)


def edit_item(edit: Edit) -> dict[str, Any]:
    """The record of an edit, without what does not exist."""
    texts = _common(edit) | {
        "kind": _RENEWAL,
        "action": edit.action,
        "account": edit.account,
        "environment": edit.environment,
        "secret": edit.secret,
        "name": edit.name,
    }
    optional = {"user_id": edit.user_id, "reason": edit.reason}
    optional |= {"date_before": _day(edit.date_before), "date_after": _day(edit.date_after)}
    item = _typed(edit, texts | {name: value for name, value in optional.items() if value is not None})
    for name in ("period_before", "period_after"):
        if (period := getattr(edit, name)) is not None:
            item[name] = {"N": str(period)}
    return item


def _day(day: date | None) -> str | None:
    return day.isoformat() if day else None


def _edit_of(item: dict[str, Any], texts: dict[str, str]) -> Edit:

    def period(name: str) -> int | None:
        return int(item[name]["N"]) if name in item else None

    def day(name: str) -> date | None:
        return date.fromisoformat(texts[name]) if name in texts else None

    return Edit(
        change_id=texts["change_id"],
        time=datetime.fromisoformat(texts["time"]),
        user_name=texts["user_name"],
        sub=texts["sub"],
        user_id=texts.get("user_id"),
        account=texts["account"],
        environment=texts["environment"],
        secret=texts["secret"],
        name=texts["name"],
        practice=item["practice"]["BOOL"],
        action=texts["action"],
        reason=texts.get("reason"),
        period_before=period("period_before"),
        period_after=period("period_after"),
        date_before=day("date_before"),
        date_after=day("date_after"),
    )


def _known[Code: StrEnum](codes: type[Code], texts: dict[str, str], name: str) -> Code | None:
    """A code that this version does not know, for example after a rollback, is read as absent."""
    try:
        return codes(texts[name]) if name in texts else None
    except ValueError:
        log_unreadable(texts["change_id"])
        return None


def log_unreadable(change_id: str | None) -> None:
    _log.error("unreadable_record", extra={"change_id": change_id})


def record_of(item: dict[str, Any]) -> Record | Edit:
    texts = {name: value["S"] for name, value in item.items() if "S" in value}
    # A record without kind is a change of a secret.
    if texts.get("kind") == _RENEWAL:
        return _edit_of(item, texts)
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
    return Record(attempt, result, cause, texts.get("notice"), _moved_date(texts))


def _moved_date(texts: dict[str, str]) -> date | None:
    try:
        return date.fromisoformat(texts["next_date"]) if "next_date" in texts else None
    except ValueError:
        log_unreadable(texts["change_id"])
        return None


class DynamoRecords:
    def __init__(self, client: Any, table: str) -> None:
        self._client = client
        self._table = table

    def create(self, attempt: Attempt) -> bool:
        return self._write(
            self._client.put_item, Item=_item(attempt), ConditionExpression="attribute_not_exists(change_id)"
        )

    def get(self, change_id: str) -> Record | None:
        found = self.find(change_id)
        return found if isinstance(found, Record) else None

    def find(self, change_id: str) -> Record | Edit | None:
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

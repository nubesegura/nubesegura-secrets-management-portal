"""Writing the register: each edit, and each date moved by a change, in one transaction with its record."""

import logging
import uuid
from collections.abc import Callable
from typing import Any

from botocore.exceptions import BotoCoreError, ClientError

from secrets_portal.adapters.outbound import clients
from secrets_portal.adapters.outbound.dynamodb_records import edit_item
from secrets_portal.adapters.outbound.dynamodb_register import DynamoRegister
from secrets_portal.application.ports.register import Moved, Saved
from secrets_portal.domain.records import Edit
from secrets_portal.domain.renewals import Code, Entry, Refused

# The first try and one more, only without an answer or after a conflict.
TRIES = 2
_FAILED_CONDITION = "ConditionalCheckFailed"
_SERVER_ERRORS = ("InternalServerError", "ServiceUnavailable")

_log = logging.getLogger("secrets_portal.register")


def create_client() -> Any:
    # One attempt: the only repetition is the one of `save`.
    return clients.client("dynamodb")


def _entry_item(entry: Entry) -> dict[str, Any]:
    texts = {
        "account": entry.account,
        "secret": entry.secret,
        "name": entry.name,
        "next_date": entry.next_date.isoformat(),
        "start_day": entry.start_day.isoformat(),
        "version": entry.version,
        "edited_by": entry.edited_by,
        "edited_at": entry.edited_at.strftime("%Y-%m-%dT%H:%M:%SZ"),
    }
    return {name: {"S": value} for name, value in texts.items()} | {"period_days": {"N": str(entry.period_days)}}


def _server_failed(error: ClientError) -> bool:
    status = error.response.get("ResponseMetadata", {}).get("HTTPStatusCode", 0)
    return status >= 500 or clients.code_of(error) in _SERVER_ERRORS


def _reasons(error: ClientError) -> list[str | None]:
    """Why each item of a cancelled transaction was refused, in the order of the request. It logs them."""
    reasons: list[Any] = error.response.get("CancellationReasons", [])
    codes = [reason.get("Code") for reason in reasons]
    # Only the codes: a reason can also carry a message and the item.
    extra = {"error": clients.code_of(error), "reason": ",".join(map(str, codes))}
    _log.info("transaction_cancelled", extra=extra)
    return codes


class DynamoEdits(DynamoRegister):
    def __init__(self, client: Any, table: str, records_table: str) -> None:
        super().__init__(client, table)
        self._records_table = records_table

    def save(self, edit: Edit, entry: Entry | None, opened: str | None) -> Saved:
        record = {
            "TableName": self._records_table,
            "Item": edit_item(edit),
            "ConditionExpression": "attribute_not_exists(change_id)",
        }
        # The same token and content in the second try: a transaction already applied answers success.
        return self._transact(
            ClientRequestToken=str(uuid.uuid4()),
            TransactItems=[{"Put": record}, self._change(edit, entry, opened)],
        )

    def _change(self, edit: Edit, entry: Entry | None, opened: str | None) -> dict[str, Any]:
        table = {"TableName": self._table}
        if opened is None and entry is not None:
            item = _entry_item(entry)
            return {"Put": table | {"Item": item, "ConditionExpression": "attribute_not_exists(account)"}}
        if entry is None:
            return {"Delete": self._opened(edit.account, edit.secret, opened or "")}
        return self._update(entry, opened or "")

    def _opened(self, account: str, secret: str, version: str) -> dict[str, Any]:
        """The entry, only as it was when it was read."""
        return {
            "TableName": self._table,
            "Key": {"account": {"S": account}, "secret": {"S": secret}},
            "ConditionExpression": "#version = :opened",
            "ExpressionAttributeNames": {"#version": "version"},
            "ExpressionAttributeValues": {":opened": {"S": version}},
        }

    def _update(self, entry: Entry, opened: str) -> dict[str, Any]:
        request = self._opened(entry.account, entry.secret, opened)
        item = _entry_item(entry)
        # The name stays as it is.
        written = ("period_days", "next_date", "start_day", "version", "edited_by", "edited_at")
        request["ExpressionAttributeNames"] |= {f"#{name}": name for name in written}
        request["ExpressionAttributeValues"] |= {f":{name}": item[name] for name in written}
        request["UpdateExpression"] = "SET " + ", ".join(f"#{name} = :{name}" for name in written)
        return {"Update": request}

    def move(self, change_id: str, entry: Entry, opened: str, may_repeat: Callable[[], bool]) -> Moved:
        record = {
            "TableName": self._records_table,
            "Key": {"change_id": {"S": change_id}},
            "UpdateExpression": "SET next_date = :date",
            "ConditionExpression": "attribute_exists(change_id) AND attribute_not_exists(next_date)",
            "ExpressionAttributeValues": {":date": {"S": entry.next_date.isoformat()}},
        }
        request = {
            "ClientRequestToken": str(uuid.uuid4()),
            "TransactItems": [{"Update": record}, self._update(entry, opened)],
        }
        unanswered = False
        for tried in range(TRIES):
            if tried and not may_repeat():
                break
            try:
                self._client.transact_write_items(**request)
                return Moved.SAVED
            except BotoCoreError as error:
                unanswered = True
                _log.warning("register_store_failed", extra={"error": clients.code_of(error)})
            except ClientError as error:
                code = clients.code_of(error)
                _log.warning("register_store_failed", extra={"error": code})
                if _server_failed(error) or code == "TransactionInProgressException":
                    unanswered = True
                    continue
                reasons = _reasons(error) if code == "TransactionCanceledException" else []
                if reasons[:1] == [_FAILED_CONDITION]:
                    return Moved.DATE_RECORDED
                # Without time for another round, the try without answer may be what it conflicts with.
                if "TransactionConflict" in reasons and unanswered and not may_repeat():
                    return Moved.UNKNOWN
                if reasons == ["None", _FAILED_CONDITION] or "TransactionConflict" in reasons:
                    return Moved.ENTRY_CHANGED
                # A refusal proves that nothing was saved only if every earlier try was answered.
                return Moved.UNKNOWN if unanswered else Moved.NOT_SAVED
        return Moved.UNKNOWN

    def _transact(self, **request: Any) -> Saved:
        unanswered = False
        for _ in range(TRIES):
            try:
                self._client.transact_write_items(**request)
                return Saved.SAVED
            except BotoCoreError as error:
                unanswered = True
                _log.warning("register_store_failed", extra={"error": clients.code_of(error)})
            except ClientError as error:
                code = clients.code_of(error)
                if _server_failed(error) or code == "TransactionInProgressException":
                    # The first try may still be applied.
                    unanswered = True
                elif code == "TransactionCanceledException":
                    reasons = _reasons(error)
                    if reasons[:1] == [_FAILED_CONDITION]:
                        return Saved.RECORD_EXISTS
                    if reasons == ["None", _FAILED_CONDITION]:
                        return Saved.ENTRY_CONDITION
                    if "TransactionConflict" not in reasons:
                        break
                else:
                    break
                _log.warning("register_store_failed", extra={"error": code})
        else:
            # No answer, or a conflict, also in the second try.
            _log.error("register_store_failed", extra={"error": "NotConfirmed"})
            raise Refused(Code.NOT_CONFIRMED)
        _log.error("register_store_failed", extra={"error": code})
        # A refusal proves that nothing was saved only if every earlier try was answered.
        raise Refused(Code.NOT_CONFIRMED if unanswered else Code.NOT_RECORDED)

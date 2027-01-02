"""Reading the register of renewals. This adapter never writes."""

import logging
from datetime import date, datetime
from typing import Any

from botocore.exceptions import BotoCoreError, ClientError

from secrets_portal.adapters.outbound import clients
from secrets_portal.application.ports.register import RegisterUnavailableError
from secrets_portal.domain.accounts import ACCOUNTS
from secrets_portal.domain.renewals import PERIODS, Entry

_log = logging.getLogger("secrets_portal.register")


def create_client() -> Any:
    # A read can be repeated.
    return clients.client("dynamodb", attempts=2)


def unavailable(error: BotoCoreError | ClientError) -> RegisterUnavailableError:
    code = clients.code_of(error)
    _log.error("register_store_failed", extra={"error": code})
    return RegisterUnavailableError(code)


def _entry(item: dict[str, Any]) -> Entry:
    try:
        entry = Entry(
            account=item["account"]["S"],
            secret=item["secret"]["S"],
            name=item["name"]["S"],
            period_days=int(item["period_days"]["N"]),
            next_date=date.fromisoformat(item["next_date"]["S"]),
            start_day=date.fromisoformat(item["start_day"]["S"]),
            version=item["version"]["S"],
            edited_by=item["edited_by"]["S"],
            edited_at=datetime.fromisoformat(item["edited_at"]["S"]),
        )
        if entry.account not in ACCOUNTS or entry.period_days not in PERIODS:
            raise ValueError
    except (KeyError, TypeError, ValueError) as error:
        # An entry that cannot be read is not left out in silence.
        _log.error("unreadable_entry")
        raise RegisterUnavailableError("UnreadableEntry") from error
    return entry


class DynamoRegister:
    def __init__(self, client: Any, table: str) -> None:
        self._client = client
        self._table = table

    def scan(self, start: Any) -> tuple[list[Entry], Any]:
        request: dict[str, Any] = {"TableName": self._table, "ConsistentRead": True}
        if start is not None:
            request["ExclusiveStartKey"] = start
        try:
            answer = self._client.scan(**request)
        except (BotoCoreError, ClientError) as error:
            raise unavailable(error) from error
        return [_entry(item) for item in answer.get("Items", ())], answer.get("LastEvaluatedKey")

    def get(self, account: str, secret: str) -> Entry | None:
        try:
            answer = self._client.get_item(
                TableName=self._table, Key={"account": {"S": account}, "secret": {"S": secret}}, ConsistentRead=True
            )
        except (BotoCoreError, ClientError) as error:
            raise unavailable(error) from error
        return _entry(answer["Item"]) if "Item" in answer else None

"""The records by month, newest first. This adapter only queries."""

from typing import Any

from botocore.exceptions import BotoCoreError, ClientError

from secrets_portal.adapters.outbound import clients
from secrets_portal.adapters.outbound.dynamodb_records import log_unreadable, record_of, unavailable
from secrets_portal.application.ports.history import Entry
from secrets_portal.application.ports.records import RecordUnavailableError

INDEX = "by-month"
ITEMS_PER_QUERY = 100


def create_client() -> Any:
    # A read can be repeated.
    return clients.client("dynamodb", attempts=2)


def _entry(item: dict[str, Any]) -> Entry:
    try:
        return Entry(item["time_id"]["S"], int(item["expires_at"]["N"]), record_of(item))
    except (KeyError, TypeError, ValueError) as error:
        # A record that cannot be read is not left out in silence.
        log_unreadable(item.get("change_id", {}).get("S"))
        raise RecordUnavailableError("UnreadableRecord") from error


class DynamoHistory:
    def __init__(self, client: Any, table: str) -> None:
        self._client = client
        self._table = table

    def query(self, month: str, before: str, start: Any) -> tuple[list[Entry], Any]:
        request: dict[str, Any] = {
            "TableName": self._table,
            "IndexName": INDEX,
            # `month` is a reserved word.
            "KeyConditionExpression": "#month = :month AND time_id < :before",
            "ExpressionAttributeNames": {"#month": "month"},
            "ExpressionAttributeValues": {":month": {"S": month}, ":before": {"S": before}},
            "ScanIndexForward": False,
            "Limit": ITEMS_PER_QUERY,
        }
        if start is not None:
            request["ExclusiveStartKey"] = start
        try:
            answer = self._client.query(**request)
        except (BotoCoreError, ClientError) as error:
            raise unavailable(error) from error
        return [_entry(item) for item in answer.get("Items", ())], answer.get("LastEvaluatedKey")

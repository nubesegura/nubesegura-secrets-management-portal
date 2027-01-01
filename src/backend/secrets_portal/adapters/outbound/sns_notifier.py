"""The email of each attempt, through the topic of attempts."""

import logging
from typing import Any

from botocore.exceptions import BotoCoreError, ClientError

from secrets_portal.adapters.outbound import clients
from secrets_portal.domain.notice import Notice

_log = logging.getLogger("secrets_portal.notice")


def create_client() -> Any:
    return clients.client("sns")


class SnsNotifier:
    def __init__(self, client: Any, topic_arn: str) -> None:
        self._client = client
        self._topic = topic_arn

    def send(self, notice: Notice) -> bool:
        try:
            self._client.publish(TopicArn=self._topic, Subject=notice.subject, Message=notice.body)
        except (BotoCoreError, ClientError) as error:
            # The alarm of a change with problems reads this event name.
            extra = {"change_id": notice.change_id, "error": clients.code_of(error)}
            _log.error("notice_failed", extra=extra)
            return False
        return True

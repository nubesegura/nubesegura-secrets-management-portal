"""SDK clients with explicit timeouts. The SDK repeats nothing that the portal did not ask for."""

from typing import Any

import boto3
from botocore.config import Config
from botocore.exceptions import BotoCoreError, ClientError

CONNECT_TIMEOUT_SECONDS = 0.5
READ_TIMEOUT_SECONDS = 1.5


def client(service: str, *, attempts: int = 1, **session: str) -> Any:
    """`session` is the Region and the credentials of another session."""
    config = Config(
        connect_timeout=CONNECT_TIMEOUT_SECONDS,
        read_timeout=READ_TIMEOUT_SECONDS,
        retries={"total_max_attempts": attempts, "mode": "standard"},
    )
    return boto3.client(service, config=config, **session)  # type: ignore[call-overload]


def code_of(error: BotoCoreError | ClientError) -> str:
    """The only part of an SDK error that is logged: its text can repeat the arguments."""
    if isinstance(error, ClientError):
        return str(error.response.get("Error", {}).get("Code", "ClientError"))
    return type(error).__name__

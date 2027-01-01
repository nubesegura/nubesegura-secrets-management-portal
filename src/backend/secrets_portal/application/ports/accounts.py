"""The target accounts, entered once per request for one person."""

from typing import Protocol

from secrets_portal.domain.causes import Cause, Failed
from secrets_portal.domain.secrets import SecretState


class WriteError(Failed):
    """A write that did not answer with success. `refused` is proof that AWS did nothing."""

    def __init__(self, cause: Cause, *, refused: bool) -> None:
        super().__init__(cause)
        self.refused = refused


class SecretSession(Protocol):
    """A session limited to one secret."""

    def describe(self) -> SecretState:
        """Raise Rejected when the secret is not available, Failed when the account does not answer."""

    def read(self, version_id: str) -> str | None:
        """Return the text of the current version, None when it is binary. Raise Rejected or Failed."""

    def put(self, version_id: str, value: str) -> None:
        """Store a version under the pending label of the portal. Raise WriteError."""

    def move_current(self, version_id: str, previous: str) -> None:
        """Make the version current, only if `previous` still is. Raise WriteError."""

    def drop_pending(self, version_id: str) -> None:
        """Remove the pending label of a version that lost. Never raises."""


class Accounts(Protocol):
    def list_secrets(self, account: str, source_identity: str) -> tuple[list[SecretState], bool]:
        """The secrets that the tag filter of AWS gives, and whether the list is complete. Raise Failed."""

    def open(
        self, account: str, secret: str, *, source_identity: str, session_name: str, write: bool, read_value: bool
    ) -> SecretSession:
        """Enter the account. Raise Failed when it is not connected or does not answer."""

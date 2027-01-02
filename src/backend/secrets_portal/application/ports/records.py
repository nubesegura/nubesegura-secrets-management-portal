"""Where the attempts are recorded. The records of edits live in the same store."""

from datetime import datetime
from typing import Protocol

from secrets_portal.domain.causes import Cause, Result
from secrets_portal.domain.records import Attempt, Edit, Record


class RecordUnavailableError(Exception):
    """The store did not answer or refused: it is not known what it holds. The message is a code."""


class RecordStore(Protocol):
    """Every method raises RecordUnavailableError."""

    def create(self, attempt: Attempt) -> bool:
        """Write the attempt, without result. False when its number already exists."""

    def get(self, change_id: str) -> Record | None:
        """The attempt with this number; None also when the number is of an edit."""

    def find(self, change_id: str) -> Record | Edit | None:
        """The record with this number, of either kind."""

    def complete(self, change_id: str, result: Result, cause: Cause | None, finished_at: datetime) -> bool:
        """Write the result once. False when the record already has one."""

    def mark_notice(self, change_id: str, *, sent: bool) -> None: ...

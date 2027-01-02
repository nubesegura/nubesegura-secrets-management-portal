"""Where the register of renewals is kept."""

from collections.abc import Callable
from enum import StrEnum
from typing import Any, Protocol

from secrets_portal.domain.records import Edit
from secrets_portal.domain.renewals import Entry


class RegisterUnavailableError(Exception):
    """The register did not answer, refused or holds an entry that cannot be read. The message is a code."""


class Saved(StrEnum):
    SAVED = "saved"
    # Nothing was written: the record of this edit already exists.
    RECORD_EXISTS = "record_exists"
    # Nothing was written: the entry is not as the edit needs it.
    ENTRY_CONDITION = "entry_condition"


class Moved(StrEnum):
    """The move of a date after a change."""

    SAVED = "saved"
    # Nothing was written: the record of the change already has a date.
    DATE_RECORDED = "date_recorded"
    # Nothing was written: somebody else touched the entry.
    ENTRY_CHANGED = "entry_changed"
    NOT_SAVED = "not_saved"
    # It may be saved.
    UNKNOWN = "unknown"


class RegisterReader(Protocol):
    def scan(self, start: Any) -> tuple[list[Entry], Any]:
        """Some entries, and where to continue or None. Raise RegisterUnavailableError."""


class RegisterStore(Protocol):
    def get(self, account: str, secret: str) -> Entry | None:
        """Raise RegisterUnavailableError."""

    def save(self, edit: Edit, entry: Entry | None, opened: str | None) -> Saved:
        """Write the record and the entry, both or neither.

        No `entry` removes it; no `opened` version demands that there is none. Raise Refused when it was not saved or
        it is not known.
        """

    def move(self, change_id: str, entry: Entry, opened: str, may_repeat: Callable[[], bool]) -> Moved:
        """Write the entry over its `opened` version and its date in the record of the change, both or neither.

        Without an answer the same write is sent once more, if `may_repeat`.
        """

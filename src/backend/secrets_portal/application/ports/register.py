"""Where the register of renewals is kept."""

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

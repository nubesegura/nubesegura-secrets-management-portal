"""What the history shows of a record and which records meet the filters."""

import re
from dataclasses import dataclass
from datetime import date
from enum import StrEnum

from secrets_portal.domain.causes import Cause, Result
from secrets_portal.domain.records import Attempt, Edit, Record

# AWS adds a hyphen and six characters to the name in the ARN.
_SUFFIX = re.compile(r"-[A-Za-z0-9]{6}$")


def shown_name(record: Record) -> str | None:
    """The name without the suffix of AWS, only when the record proves that it has one.

    A write, done or in doubt, comes after the check that the name is the one of the secret. Any other record keeps
    the name as it was sent: cutting it could show another secret.
    """
    secret = record.attempt.secret
    written = record.result is Result.CHANGED or record.cause is Cause.NOT_CONFIRMED
    return _SUFFIX.sub("", secret) if secret and written else secret


def shown_result(record: Record) -> Result:
    # A record whose end was never written.
    return record.result or Result.UNKNOWN


class Kind(StrEnum):
    CHANGES = "changes"
    RENEWALS = "renewals"


@dataclass(frozen=True)
class Filters:
    first: date | None = None
    last: date | None = None
    account: str | None = None
    # Parts of the text, without distinguishing case.
    secret: str | None = None
    person: str | None = None
    result: Result | None = None
    # Only changes of secrets, only edits of renewals, or both.
    kind: Kind | None = None

    def match(self, record: Record | Edit) -> bool:
        """Every filter but the dates, which limit where the records are read."""
        if isinstance(record, Edit):
            # An edit has no result.
            if self.kind is Kind.CHANGES or self.result is not None:
                return False
            attempt: Edit | Attempt = record
        else:
            if self.kind is Kind.RENEWALS or self.result not in (None, shown_result(record)):
                return False
            attempt = record.attempt
        return (
            self.account in (None, attempt.account)
            and (self.secret is None or self.secret.casefold() in (attempt.secret or "").casefold())
            and (self.person is None or self.person.casefold() in attempt.user_name.casefold())
        )

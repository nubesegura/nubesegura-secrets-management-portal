"""What the history shows of a record and which records meet the filters."""

import re
from dataclasses import dataclass
from datetime import date

from secrets_portal.domain.causes import Result
from secrets_portal.domain.records import Record

# AWS adds a hyphen and six characters to the name in the ARN.
_SUFFIX = re.compile(r"-[A-Za-z0-9]{6}$")


def shown_name(secret: str) -> str:
    return _SUFFIX.sub("", secret)


def shown_result(record: Record) -> Result:
    # A record whose end was never written.
    return record.result or Result.UNKNOWN


@dataclass(frozen=True)
class Filters:
    first: date | None = None
    last: date | None = None
    account: str | None = None
    # Parts of the text, without distinguishing case.
    secret: str | None = None
    person: str | None = None
    result: Result | None = None

    def match(self, record: Record) -> bool:
        """Every filter but the dates, which limit where the records are read."""
        attempt = record.attempt
        return (
            self.account in (None, attempt.account)
            and (self.secret is None or self.secret.casefold() in shown_name(attempt.secret or "").casefold())
            and (self.person is None or self.person.casefold() in attempt.user_name.casefold())
            and self.result in (None, shown_result(record))
        )

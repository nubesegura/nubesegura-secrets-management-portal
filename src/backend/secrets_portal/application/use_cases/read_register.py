"""The whole register, as far as its limits allow."""

from collections.abc import Callable
from dataclasses import dataclass
from datetime import date, datetime

from secrets_portal.application.ports.register import RegisterReader
from secrets_portal.domain.renewals import Entry, ordered

MAX_ENTRIES = 5000
READ_SECONDS = 2.0
MAX_PAGES = 100


@dataclass(frozen=True)
class Listing:
    today: date
    entries: list[Entry]
    complete: bool


class ReadRegister:
    def __init__(
        self, register: RegisterReader, *, clock: Callable[[], datetime], monotonic: Callable[[], float]
    ) -> None:
        self._register = register
        self._clock = clock
        self._monotonic = monotonic

    def __call__(self) -> Listing:
        """Raise RegisterUnavailableError."""
        deadline = self._monotonic() + READ_SECONDS
        found: list[Entry] = []
        start = None
        for _ in range(MAX_PAGES):
            entries, start = self._register.scan(start)
            found += entries
            if start is None or len(found) > MAX_ENTRIES or self._monotonic() >= deadline:
                break
        complete = start is None and len(found) <= MAX_ENTRIES
        return Listing(self._clock().date(), ordered(found[:MAX_ENTRIES]), complete)

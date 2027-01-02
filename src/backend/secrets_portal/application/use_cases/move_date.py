"""The date of the register after a change of a secret: the last step, which never changes what happened.

In doubt the earlier date stays. Nothing of the register leaves this module as an error.
"""

import logging
import uuid
from collections.abc import Callable
from dataclasses import replace

from secrets_portal.application.ports.register import Moved, RegisterStore, RegisterUnavailableError
from secrets_portal.domain.records import Attempt, Record
from secrets_portal.domain.renewals import Renewal, Status, next_after

# Seconds of the function that must be left to start, and for each call.
SECONDS_TO_START = 7
SECONDS_FOR_A_CALL = 3
# The first one, and one more after somebody else touched the entry.
ROUNDS = 2

_log = logging.getLogger("secrets_portal.change")


class MoveDate:
    def __init__(self, register: RegisterStore) -> None:
        self._register = register

    def after_change(self, attempt: Attempt, time_left: Callable[[], float]) -> Renewal | None:
        """For an attempt that changed the secret. None when the secret is not registered."""
        try:
            renewal = self._move(attempt, time_left)
        except Exception as error:
            _log.error("unexpected_error", extra={"change_id": attempt.change_id, "error": type(error).__name__})
            renewal = Renewal(Status.NOT_CHECKED)
        if renewal and renewal.status in (Status.NOT_UPDATED, Status.NOT_CHECKED):
            _log.warning("date_not_moved", extra={"change_id": attempt.change_id, "result": renewal.status.value})
        return renewal

    def of_record(self, record: Record) -> Renewal | None:
        """For the repetition of a request whose attempt changed the secret. It only reads."""
        if record.next_date:
            return Renewal(Status.UPDATED, record.next_date)
        attempt = record.attempt
        try:
            entry = self._register.get(attempt.account or "", attempt.secret or "")
        except Exception as error:
            _log.warning("date_not_read", extra={"change_id": attempt.change_id, "error": type(error).__name__})
            return Renewal(Status.NOT_CHECKED)
        if entry is None:
            return None
        if entry.start_day > attempt.time.date():
            return Renewal(Status.KEPT, entry.next_date)
        return Renewal(Status.NOT_UPDATED)

    def _move(self, attempt: Attempt, time_left: Callable[[], float]) -> Renewal | None:
        # The day in UTC when the attempt started: never later than the change.
        day = attempt.time.date()
        if time_left() < SECONDS_TO_START:
            return Renewal(Status.NOT_CHECKED)

        def may_call() -> bool:
            return time_left() >= SECONDS_FOR_A_CALL

        for round_ in range(ROUNDS):
            if round_ and not may_call():
                break
            try:
                entry = self._register.get(attempt.account or "", attempt.secret or "")
            except RegisterUnavailableError:
                # After the first round it is known that nothing was saved.
                return Renewal(Status.NOT_UPDATED if round_ else Status.NOT_CHECKED)
            if entry is None:
                return None
            if entry.start_day > day:
                return Renewal(Status.KEPT, entry.next_date)
            if not may_call():
                break
            moved = replace(
                entry,
                next_date=next_after(entry, day),
                start_day=day,
                version=str(uuid.uuid4()),
                edited_by=attempt.user_name,
                edited_at=attempt.time,
            )
            saved = self._register.move(attempt.change_id, moved, entry.version, may_call)
            if saved in (Moved.SAVED, Moved.DATE_RECORDED):
                return Renewal(Status.UPDATED, moved.next_date)
            if saved is Moved.UNKNOWN:
                return Renewal(Status.NOT_CHECKED)
            if saved is Moved.NOT_SAVED:
                break
        return Renewal(Status.NOT_UPDATED)

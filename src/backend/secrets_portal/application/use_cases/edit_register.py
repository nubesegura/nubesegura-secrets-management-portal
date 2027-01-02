"""One edit of the register: saved together with its record, or not at all."""

from collections.abc import Callable, Collection
from dataclasses import dataclass, replace
from datetime import date, datetime

from secrets_portal.application.ports.accounts import Accounts
from secrets_portal.application.ports.records import RecordStore, RecordUnavailableError
from secrets_portal.application.ports.register import RegisterStore, RegisterUnavailableError, Saved
from secrets_portal.application.use_cases.change_secret import Person
from secrets_portal.domain.accounts import ACCOUNTS, REGION
from secrets_portal.domain.causes import Failed, Rejected
from secrets_portal.domain.records import Action, Edit, Record
from secrets_portal.domain.renewals import Code, Entry, Refused, Request, check


@dataclass(frozen=True)
class Done:
    # None after a removal.
    entry: Entry | None
    today: date


class EditRegister:
    def __init__(
        self,
        register: RegisterStore,
        records: RecordStore,
        accounts: Accounts,
        *,
        connected: Collection[str],
        clock: Callable[[], datetime],
    ) -> None:
        self._register = register
        self._records = records
        self._accounts = accounts
        self._connected = connected
        self._clock = clock

    def __call__(self, person: Person, request: Request) -> Done:
        """Raise Refused."""
        now = self._clock().replace(microsecond=0)
        # First of all: a repeated request finds another version, or a later day, although it was saved.
        stored = self._stored(request.edit_id)
        if stored is not None:
            return self._again(stored, person, request, now.date())
        check(request, now.date())
        # An entry of an account that is no longer connected can only be removed.
        if request.action is not Action.REMOVE and request.account not in self._connected:
            raise Refused(Code.ACCOUNT_NOT_AVAILABLE)
        current = None
        if request.action is Action.REGISTER:
            name = self._enabled_name(person, request)
        else:
            current = self._current(request, Code.NOT_RECORDED)
            if current is None:
                # A first copy of this request may have removed it since the record was looked for.
                stored = self._stored(request.edit_id)
                if stored is not None:
                    return self._again(stored, person, request, now.date())
                raise Refused(Code.CHANGED_MEANWHILE)
            name = current.name
        entry = None if request.action is Action.REMOVE else _entry(person, request, now, current, name)
        saved = self._register.save(_record(person, request, now, current, name), entry, request.version)
        if saved is Saved.SAVED:
            return Done(entry, now.date())
        if saved is Saved.ENTRY_CONDITION:
            is_new = request.action is Action.REGISTER
            raise Refused(Code.ALREADY_REGISTERED if is_new else Code.CHANGED_MEANWHILE)
        stored = self._stored(request.edit_id)
        if stored is None:
            raise Refused(Code.NOT_CONFIRMED)
        return self._again(stored, person, request, now.date())

    def _stored(self, edit_id: str) -> Record | Edit | None:
        try:
            return self._records.find(edit_id)
        except RecordUnavailableError as error:
            # It may be the repetition of an edit that was saved.
            raise Refused(Code.NOT_CONFIRMED) from error

    def _current(self, request: Request, if_unavailable: Code) -> Entry | None:
        try:
            return self._register.get(request.account, request.secret)
        except RegisterUnavailableError as error:
            raise Refused(if_unavailable) from error

    def _again(self, stored: Record | Edit, person: Person, request: Request, today: date) -> Done:
        """The saved result, with the entry as it is now, for the same person and fields only."""
        same = isinstance(stored, Edit) and (
            stored.sub,
            stored.action,
            stored.account,
            stored.secret,
            stored.reason,
            stored.period_after,
            stored.date_after and stored.date_after.isoformat(),
        ) == (
            person.sub,
            request.action,
            request.account,
            request.secret,
            request.reason,
            request.period_days,
            request.next_date,
        )
        if not same:
            raise Refused(Code.BAD_REQUEST)
        if request.action is Action.REMOVE:
            return Done(None, today)
        return Done(self._current(request, Code.NOT_CONFIRMED), today)

    def _enabled_name(self, person: Person, request: Request) -> str:
        """The name of a secret that is enabled and changeable now. Its value is never read."""
        try:
            session = self._accounts.open(
                request.account,
                request.secret,
                source_identity=person.user_id or "",
                session_name=f"sp-{request.edit_id}",
                write=False,
                read_value=False,
            )
            state = session.describe()
        except Rejected as error:
            raise Refused(Code.SECRET_NOT_AVAILABLE) from error
        except Failed as error:
            raise Refused(Code.ACCOUNT_NOT_AVAILABLE) from error
        if not state.is_shown or state.secret != request.secret:
            raise Refused(Code.SECRET_NOT_AVAILABLE)
        if state.why_not(REGION):
            raise Refused(Code.NOT_CHANGEABLE)
        return state.name


def _new_date(request: Request) -> date | None:
    return date.fromisoformat(request.next_date) if request.next_date else None


def _entry(person: Person, request: Request, now: datetime, current: Entry | None, name: str) -> Entry:
    """A new entry, or the current one with the new period and date."""
    next_date, period = _new_date(request), request.period_days
    assert next_date is not None and period is not None  # noqa: S101 - the shape of the action demands both
    if current is None:
        return Entry(
            request.account,
            request.secret,
            name,
            period,
            next_date,
            now.date(),
            request.edit_id,
            person.user_name,
            now,
        )
    return replace(
        current,
        period_days=period,
        next_date=next_date,
        version=request.edit_id,
        edited_by=person.user_name,
        edited_at=now,
    )


def _record(person: Person, request: Request, now: datetime, current: Entry | None, name: str) -> Edit:
    return Edit(
        change_id=request.edit_id,
        time=now,
        user_name=person.user_name,
        sub=person.sub,
        user_id=person.user_id,
        account=request.account,
        environment=ACCOUNTS[request.account].environment,
        secret=request.secret,
        name=name,
        practice=request.account == "practice",
        action=request.action,
        reason=request.reason,
        period_before=current.period_days if current else None,
        period_after=request.period_days,
        date_before=current.next_date if current else None,
        date_after=_new_date(request),
    )

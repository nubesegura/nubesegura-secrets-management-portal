"""One attempt to change a secret, in the order of the design: record, write, move, record, email.

Only after all of it, and only for a secret that changed, the date of the register of renewals is moved.

From the step that can change what applications read, only proof that nothing was written gives `rejected` or
`failed`; every doubt is `unknown`.
"""

import contextlib
import logging
import uuid
from collections.abc import Callable
from dataclasses import dataclass, replace
from datetime import UTC, datetime

from secrets_portal.application.ports.accounts import Accounts, SecretSession, WriteError
from secrets_portal.application.ports.envelope import Envelope
from secrets_portal.application.ports.notices import Notifier
from secrets_portal.application.ports.records import RecordStore, RecordUnavailableError
from secrets_portal.application.use_cases.move_date import MoveDate
from secrets_portal.domain.accounts import ACCOUNTS, REGION
from secrets_portal.domain.causes import AttemptError, Cause, Failed, Rejected, Result
from secrets_portal.domain.context import Context, parse_context, readable_fields, require_user
from secrets_portal.domain.notice import notice_of
from secrets_portal.domain.records import Attempt, Record
from secrets_portal.domain.renewals import Renewal
from secrets_portal.domain.secrets import CURRENT, PREVIOUS, SecretState, is_secret_id
from secrets_portal.domain.values import change_one_key, check_new_value

# Below this, neither the write nor the move of the label starts: each call that follows waits 2 seconds at most.
SECONDS_TO_WRITE = 12
# To repeat a write: 2 seconds for it, 4 for the reads and 8 to record and notify.
SECONDS_TO_REPEAT = 14
LOOKS = 3
LOOK_SECONDS = 2.0
COMPLETE_ATTEMPTS = 2
# What makes a repeated request the same one.
_SAME = ("sub", "account", "secret", "way", "key_name", "reason", "expected_version", "key_id")

_log = logging.getLogger("secrets_portal.change")

Outcome = tuple[Result, Cause | None]


@dataclass(frozen=True)
class Person:
    user_name: str
    sub: str
    # None when the directory could not say who the user is.
    user_id: str | None


@dataclass(frozen=True)
class ChangeRequest:
    context: str
    wrapped_key: bytes
    iv: bytes
    ciphertext: bytes


@dataclass(frozen=True)
class Answer:
    change_id: str
    result: Result
    cause: Cause | None
    time: datetime
    notice_sent: bool
    # The request had already been recorded: this is what happened with it.
    repeated: bool = False
    # None unless the secret changed and it is, or may be, in the register of renewals.
    renewal: Renewal | None = None


class NotRecordedError(Exception):
    """The attempt could not be recorded, so nothing changed."""


class ChangeSecret:
    def __init__(
        self,
        envelope: Envelope,
        accounts: Accounts,
        records: RecordStore,
        notifier: Notifier,
        dates: MoveDate,
        *,
        practice: bool,
        monotonic: Callable[[], float],
    ) -> None:
        self._envelope = envelope
        self._accounts = accounts
        self._records = records
        self._notifier = notifier
        self._dates = dates
        self._practice = practice
        self._monotonic = monotonic

    def __call__(self, person: Person, request: ChangeRequest, time_left: Callable[[], float]) -> Answer:
        # The ID of the version that this attempt stores: chosen here, never taken from the request.
        version_id = str(uuid.uuid4())
        attempt = replace(self._attempt(person, request.context), version_id=version_id)
        if not self._create(attempt, Result.FAILED):
            repeated = self._repeated(attempt)
            if repeated:
                return repeated
            return self._end_as_new(attempt, (Result.REJECTED, Cause.REPEATED_ID))
        done = self._finish(attempt, self._apply(attempt.change_id, version_id, person, request, time_left))
        if done.result is Result.CHANGED:
            done = replace(done, renewal=self._dates.after_change(attempt, time_left))
        return done

    def refuse(self, person: Person, context: str | None, cause: Cause) -> Answer:
        """Record and notify a request that is refused before it is read."""
        attempt = self._attempt(person, context)
        if not self._create(attempt, Result.REJECTED):
            # A page repeats when it lost the answer, and the first copy may have changed the secret.
            repeated = self._repeated(attempt)
            if repeated:
                return repeated
            return self._end_as_new(attempt, (Result.REJECTED, cause))
        return self._finish(attempt, (Result.REJECTED, cause))

    def _attempt(self, person: Person, context: str | None) -> Attempt:
        fields = readable_fields(context)
        account = ACCOUNTS.get(fields.get("account", ""))
        return Attempt(
            change_id=fields.get("change_id") or str(uuid.uuid4()),
            time=datetime.now(UTC).replace(microsecond=0),
            user_name=person.user_name,
            sub=person.sub,
            user_id=person.user_id,
            account=fields.get("account"),
            environment=account.environment if account else None,
            secret=fields.get("secret"),
            way=fields.get("way"),
            key_name=fields.get("key_name"),
            reason=fields.get("reason"),
            expected_version=fields.get("expected_version"),
            key_id=fields.get("key_id"),
            practice=self._practice,
        )

    def _create(self, attempt: Attempt, result_if_lost: Result) -> bool:
        """False when the number exists. Without a record the email is still tried and nothing else happens."""
        try:
            return self._records.create(attempt)
        except RecordUnavailableError as error:
            _log.error("record_not_written", extra={"change_id": attempt.change_id})
            self._notifier.send(notice_of(attempt, result_if_lost))
            raise NotRecordedError from error

    def _repeated(self, attempt: Attempt) -> Answer | None:
        """The answer of the same person and context sent again; None for any other use of the number."""
        try:
            stored = self._records.get(attempt.change_id)
        except RecordUnavailableError:
            # The first copy may have changed the secret.
            _log.error("result_unknown", extra={"change_id": attempt.change_id})
            return Answer(
                attempt.change_id, Result.UNKNOWN, Cause.NOT_CONFIRMED, attempt.time, notice_sent=False, repeated=True
            )
        if stored is None or any(getattr(stored.attempt, name) != getattr(attempt, name) for name in _SAME):
            return None
        answer = _stored_answer(stored)
        if answer.result is Result.CHANGED:
            answer = replace(answer, renewal=self._dates.of_record(stored))
        return answer

    def _end_as_new(self, attempt: Attempt, outcome: Outcome) -> Answer:
        """A number that is already used: the attempt gets one of the server."""
        attempt = replace(attempt, change_id=str(uuid.uuid4()))
        self._create(attempt, outcome[0])
        return self._finish(attempt, outcome)

    def _apply(
        self,
        change_id: str,
        version_id: str,
        person: Person,
        request: ChangeRequest,
        time_left: Callable[[], float],
    ) -> Outcome:
        try:
            session, previous, value = self._prepare(change_id, person, request)
            if time_left() < SECONDS_TO_WRITE:
                raise Failed(Cause.NO_TIME)
            if previous is not None:
                # Not current yet: applications do not see it.
                session.put(version_id, value)
                if time_left() < SECONDS_TO_WRITE:
                    raise Failed(Cause.NO_TIME)
        except AttemptError as error:
            return Result.REJECTED if isinstance(error, Rejected) else Result.FAILED, error.cause
        except Exception as error:
            _log.error("unexpected_error", extra={"change_id": change_id, "error": type(error).__name__})
            return Result.FAILED, Cause.INTERNAL_ERROR
        try:
            return self._commit(session, version_id, previous, value, time_left)
        except Exception as error:
            _log.error("unexpected_error", extra={"change_id": change_id, "error": type(error).__name__})
            return Result.UNKNOWN, Cause.NOT_CONFIRMED

    def _prepare(self, change_id: str, person: Person, request: ChangeRequest) -> tuple[SecretSession, str | None, str]:
        """Every check before the first write: the session, the version to replace and the text to store."""
        context = self._context(person, request.context)
        value = self._envelope.open(
            key_id=context.key_id,
            wrapped_key=request.wrapped_key,
            iv=request.iv,
            ciphertext=request.ciphertext,
            aad=request.context.encode(),
        )
        check_new_value(context.way, value)
        if person.user_id is None:
            raise Failed(Cause.INTERNAL_ERROR)
        session = self._accounts.open(
            context.account,
            context.secret,
            source_identity=person.user_id,
            session_name=f"sp-{change_id}",
            write=True,
            read_value=context.way == "key",
        )
        state = session.describe()
        # A name without the suffix of AWS would reach the secret: only the exact one of the context counts.
        if not state.is_shown or state.secret != context.secret:
            raise Rejected(Cause.SECRET_NOT_AVAILABLE)
        if state.why_not(REGION):
            raise Rejected(Cause.NOT_CHANGEABLE)
        previous = state.current_version
        if previous != context.expected_version:
            raise Rejected(Cause.CHANGED_MEANWHILE)
        if context.way == "key" and previous is not None:
            current = session.read(previous)
            if current is None:
                raise Rejected(Cause.NOT_JSON_OBJECT)
            value = change_one_key(current, context.key_name or "", value)
        return session, previous, value

    def _context(self, person: Person, text: str) -> Context:
        context = parse_context(text)
        require_user(context, person.sub)
        if context.account not in ACCOUNTS or not is_secret_id(context.secret):
            raise Rejected(Cause.SECRET_NOT_AVAILABLE)
        return context

    def _commit(
        self,
        session: SecretSession,
        version_id: str,
        previous: str | None,
        value: str,
        time_left: Callable[[], float],
    ) -> Outcome:
        """The write that makes the value current, and what is known about it."""

        def write() -> WriteError | None:
            try:
                if previous is None:
                    # The first version of an empty secret becomes current by itself.
                    session.put(version_id, value)
                else:
                    session.move_current(version_id, previous)
            except WriteError as error:
                return error
            return None

        failure = write()
        if failure is None and previous is not None:
            return Result.CHANGED, None
        outcome = self._look(session, version_id, previous, failure)
        if outcome is None and time_left() >= SECONDS_TO_REPEAT:
            # No answer and the old state: the same call once more.
            write()
            # The first call still has no answer, whatever the second one says.
            outcome = self._look(session, version_id, previous, failure)
        return outcome or (Result.UNKNOWN, Cause.NOT_CONFIRMED)

    def _look(
        self, session: SecretSession, version_id: str, previous: str | None, failure: WriteError | None
    ) -> Outcome | None:
        """The decision table. None: the call had no answer and nothing shows it yet."""
        state = self._describe_again(session)
        if state is None:
            return Result.UNKNOWN, Cause.NOT_CONFIRMED
        if {CURRENT, PREVIOUS} & set(state.versions.get(version_id, ())):
            return Result.CHANGED, None
        current = state.current_version
        if current is not None and current != previous and current != version_id:
            # A label does not tell whether the version was current for a while: only the answer of the write does.
            refused = failure is not None and failure.refused
            if not (refused or (previous is None and failure is None)):
                return Result.UNKNOWN, Cause.NOT_CONFIRMED
            if version_id in state.versions:
                session.drop_pending(version_id)
            return Result.REJECTED, Cause.CHANGED_MEANWHILE
        if current == previous and failure is not None:
            return (Result.FAILED, failure.cause) if failure.refused else None
        return Result.UNKNOWN, Cause.NOT_CONFIRMED

    def _describe_again(self, session: SecretSession) -> SecretState | None:
        deadline = self._monotonic() + LOOK_SECONDS
        for _ in range(LOOKS):
            try:
                return session.describe()
            except AttemptError:
                if self._monotonic() >= deadline:
                    break
        return None

    def _finish(self, attempt: Attempt, outcome: Outcome) -> Answer:
        result, cause = outcome
        if not self._complete(attempt.change_id, result, cause):
            _log.error("record_not_written", extra={"change_id": attempt.change_id})
            result, cause = Result.UNKNOWN, Cause.RESULT_NOT_RECORDED
        if result is Result.UNKNOWN:
            _log.error("result_unknown", extra={"change_id": attempt.change_id})
        sent = self._notifier.send(notice_of(attempt, result))
        # Without the mark the history shows the notice as not confirmed; the store logs the failure.
        with contextlib.suppress(RecordUnavailableError):
            self._records.mark_notice(attempt.change_id, sent=sent)
        return Answer(attempt.change_id, result, cause, attempt.time, sent)

    def _complete(self, change_id: str, result: Result, cause: Cause | None) -> bool:
        for _ in range(COMPLETE_ATTEMPTS):
            try:
                if self._records.complete(change_id, result, cause, datetime.now(UTC)):
                    return True
                # A first attempt whose answer was lost left this same result.
                stored = self._records.get(change_id)
                return stored is not None and (stored.result, stored.cause) == (result, cause)
            except RecordUnavailableError:
                continue
        return False


def _stored_answer(stored: Record) -> Answer:
    attempt = stored.attempt
    result, cause = (stored.result, stored.cause) if stored.result else (Result.UNKNOWN, Cause.IN_PROGRESS)
    return Answer(attempt.change_id, result, cause, attempt.time, stored.notice == "sent", repeated=True)

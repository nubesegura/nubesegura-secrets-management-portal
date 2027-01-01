"""What the portal shows of the accounts: the enabled secrets and what the change form needs."""

from dataclasses import dataclass

from secrets_portal.application.ports.accounts import Accounts
from secrets_portal.application.ports.envelope import Envelope, PublicKey
from secrets_portal.domain.accounts import ACCOUNTS, REGION
from secrets_portal.domain.causes import Cause, Rejected
from secrets_portal.domain.secrets import SecretState, is_secret_id


@dataclass(frozen=True)
class Form:
    state: SecretState
    why_not: str | None
    key: PublicKey


class ReadSecrets:
    def __init__(self, accounts: Accounts, envelope: Envelope) -> None:
        self._accounts = accounts
        self._envelope = envelope

    def enabled(self, account: str, source_identity: str) -> tuple[list[tuple[SecretState, str | None]], bool]:
        """Each enabled secret with why it is not changeable, and whether the list is complete."""
        states, complete = self._accounts.list_secrets(account, source_identity)
        shown = sorted((state for state in states if state.is_shown), key=lambda state: state.name)
        return [(state, state.why_not(REGION)) for state in shown], complete

    def form(self, account: str, secret: str, source_identity: str, session_name: str) -> Form:
        """Raise Rejected with the one cause of criterion 8.4 for anything that is not an enabled secret."""
        if account not in ACCOUNTS or not is_secret_id(secret):
            raise Rejected(Cause.SECRET_NOT_AVAILABLE)
        session = self._accounts.open(
            account,
            secret,
            source_identity=source_identity,
            session_name=session_name,
            write=False,
            read_value=False,
        )
        state = session.describe()
        if not state.is_shown or state.secret != secret:
            raise Rejected(Cause.SECRET_NOT_AVAILABLE)
        return Form(state, state.why_not(REGION), self._envelope.public_key())

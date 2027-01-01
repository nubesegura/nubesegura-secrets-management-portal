"""The email of an attempt: who, when, account, secret and result. Neither value nor reason."""

from dataclasses import dataclass

from secrets_portal.domain.accounts import ACCOUNTS
from secrets_portal.domain.causes import Result
from secrets_portal.domain.records import Attempt

# The longest name of a secret.
MAX_FIELD = 512


@dataclass(frozen=True)
class Notice:
    change_id: str
    subject: str
    body: str


def printable(value: str) -> str:
    """One line of bounded length, safe to repeat in an email or a log."""
    return "".join(character if character.isprintable() else " " for character in value[:MAX_FIELD])


def _line(value: str | None) -> str:
    """A field of the request cannot add lines to the email, nor make it long."""
    return "not read" if value is None else printable(value)


def _account_name(attempt: Attempt) -> str:
    if attempt.practice:
        return ACCOUNTS["practice"].name
    account = ACCOUNTS.get(attempt.account or "")
    # A name that is not in the list is not repeated.
    return account.name if account else "Unknown account"


def notice_of(attempt: Attempt, result: Result) -> Notice:
    account, outcome = _account_name(attempt), result.value.capitalize()
    body = "\n".join(
        (
            f"Person: {_line(attempt.user_name)}",
            f"Time: {attempt.time:%Y-%m-%d %H:%M:%S} UTC",
            f"Account: {account}",
            f"Secret: {_line(attempt.secret)}",
            f"Result: {outcome}",
            f"Record: {attempt.change_id}",
        )
    )
    return Notice(attempt.change_id, f"[Secrets portal] {outcome} - {account}", body)

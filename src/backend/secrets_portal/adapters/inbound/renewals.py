"""An entry of the register as both of its routes answer it."""

from datetime import date
from typing import Any

from secrets_portal.domain.accounts import ACCOUNTS
from secrets_portal.domain.renewals import Entry, days_left


def shown_entry(entry: Entry, today: date) -> dict[str, Any]:
    account = ACCOUNTS[entry.account]
    return {
        "account": account.slug,
        # The page does not know the name of an account that is no longer connected.
        "account_name": account.name,
        "environment": account.environment,
        "secret": entry.secret,
        "name": entry.name,
        "period_days": entry.period_days,
        "next_date": entry.next_date.isoformat(),
        "days_left": days_left(entry, today),
        "start_day": entry.start_day.isoformat(),
        "version": entry.version,
        "edited_by": entry.edited_by,
        "edited_at": entry.edited_at.strftime("%Y-%m-%dT%H:%M:%SZ"),
    }

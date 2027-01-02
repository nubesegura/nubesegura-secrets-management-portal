"""Routes of the history function: `GET /api/session`, `GET /api/history` and `GET /api/renewals`."""

import base64
import binascii
import re
from collections.abc import Mapping, Sequence
from dataclasses import asdict
from datetime import date, datetime
from typing import Any

from secrets_portal.adapters.inbound.api import App, Caller, Response, Route, answer, error, serve
from secrets_portal.adapters.inbound.renewals import shown_entry
from secrets_portal.application.ports.records import RecordUnavailableError
from secrets_portal.application.ports.register import RegisterUnavailableError
from secrets_portal.application.use_cases.authorize import Authorizer, Decision
from secrets_portal.application.use_cases.read_history import ReadHistory
from secrets_portal.application.use_cases.read_register import ReadRegister
from secrets_portal.domain.access import Access
from secrets_portal.domain.accounts import ACCOUNTS, Account
from secrets_portal.domain.causes import Result
from secrets_portal.domain.history import Filters, Kind, shown_name, shown_result
from secrets_portal.domain.records import Edit, Record

MAX_TEXT = 512
_NAMES = {"from", "to", "account", "secret", "person", "result", "type", "cursor"}
_DAY = re.compile(r"\d{4}-\d{2}-\d{2}", re.ASCII)
_POSITION = re.compile(r"\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}Z(#[0-9a-f-]{36})?", re.ASCII)


def _stamp(time: datetime) -> str:
    return time.strftime("%Y-%m-%dT%H:%M:%SZ")


def _day(text: str) -> date:
    if not _DAY.fullmatch(text):
        raise ValueError
    return date.fromisoformat(text)


def _mark(position: str) -> str:
    return base64.urlsafe_b64encode(position.encode()).decode()


def _position(mark: str) -> str:
    try:
        text = base64.b64decode(mark, altchars=b"-_", validate=True).decode("ascii")
    except binascii.Error as failure:
        raise ValueError from failure
    if not _POSITION.fullmatch(text):
        raise ValueError
    # A date that does not exist is refused here, not inside the search.
    datetime.fromisoformat(text[:19])
    return text


def _filters(query: Mapping[str, str]) -> tuple[Filters, str | None]:
    """Raise ValueError for anything that is not a filter of the contract."""
    if not set(query) <= _NAMES or not all(0 < len(value) <= MAX_TEXT for value in query.values()):
        raise ValueError
    account = query.get("account")
    if account is not None and account not in ACCOUNTS:
        raise ValueError
    filters = Filters(
        first=_day(query["from"]) if "from" in query else None,
        last=_day(query["to"]) if "to" in query else None,
        account=account,
        secret=query.get("secret"),
        person=query.get("person"),
        result=Result(query["result"]) if "result" in query else None,
        kind=Kind(query["type"]) if "type" in query else None,
    )
    return filters, _position(query["cursor"]) if "cursor" in query else None


def _shown(record: Record) -> dict[str, Any]:
    attempt = record.attempt
    # Only a change that moved a date of the register says so.
    moved = {"next_date": record.next_date.isoformat()} if record.next_date else {}
    return moved | {
        "kind": "change",
        "change_id": attempt.change_id,
        "time": _stamp(attempt.time),
        "user_name": attempt.user_name,
        "account": attempt.account,
        "environment": attempt.environment,
        "secret": shown_name(record),
        "way": attempt.way,
        "key_name": attempt.key_name,
        "reason": attempt.reason,
        "result": shown_result(record).value,
        "cause": record.cause and record.cause.value,
        "notice": record.notice or "not_confirmed",
        "practice": attempt.practice,
    }


def _edit_shown(edit: Edit) -> dict[str, Any]:
    return {
        "kind": "renewal",
        "change_id": edit.change_id,
        "time": _stamp(edit.time),
        "user_name": edit.user_name,
        "account": edit.account,
        "environment": edit.environment,
        "secret": edit.name,
        "reason": edit.reason,
        # A page that only knows changes rejects the whole list if one of their fields is missing.
        "way": None,
        "key_name": None,
        "result": None,
        "cause": None,
        "notice": "not_confirmed",
        "practice": edit.practice,
        "action": edit.action,
        "period_before": edit.period_before,
        "period_after": edit.period_after,
        "date_before": edit.date_before and edit.date_before.isoformat(),
        "date_after": edit.date_after and edit.date_after.isoformat(),
    }


def history_app(
    authorizer: Authorizer,
    mode: str,
    accounts: Sequence[Account],
    account_ids: Mapping[str, str],
    read: ReadHistory,
    register: ReadRegister,
) -> App:
    def session(event: Mapping[str, Any], caller: Caller, decision: Decision) -> Response:
        if event.get("queryStringParameters"):
            return error(400, "bad_request", event)
        shown = accounts if decision.access > Access.NONE else ()
        return answer(
            200,
            {
                "user_name": caller.user_name,
                "access": decision.access.name.lower(),
                "mode": mode,
                "accounts": [asdict(account) | {"account_id": account_ids[account.slug]} for account in shown],
            },
        )

    def history(event: Mapping[str, Any], _: Caller, __: Decision) -> Response:
        try:
            filters, before = _filters(event.get("queryStringParameters") or {})
        except ValueError:
            return error(400, "bad_request", event)
        try:
            page = read(filters, before)
        except RecordUnavailableError:
            return error(503, "history_not_available", event)
        return answer(
            200,
            {
                "records": [
                    _edit_shown(record) if isinstance(record, Edit) else _shown(record) for record in page.records
                ],
                "searched_until": _stamp(page.searched_until),
                "next": None if page.next is None else _mark(page.next),
            },
        )

    def renewals(event: Mapping[str, Any], _: Caller, __: Decision) -> Response:
        if event.get("queryStringParameters"):
            return error(400, "bad_request", event)
        try:
            listing = register()
        except RegisterUnavailableError:
            return error(503, "renewals_not_available", event)
        entries = [shown_entry(entry, listing.today) for entry in listing.entries]
        return answer(200, {"today": listing.today.isoformat(), "complete": listing.complete, "entries": entries})

    routes = {
        "GET /api/session": Route(session, Access.NONE),
        "GET /api/history": Route(history, Access.AUDITOR),
        "GET /api/renewals": Route(renewals, Access.AUDITOR),
    }
    return serve(routes, authorizer)

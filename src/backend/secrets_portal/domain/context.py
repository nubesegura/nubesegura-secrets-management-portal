"""The `context` of a change: the only source of account, secret, way, key name and reason."""

import re
from collections.abc import Callable
from dataclasses import dataclass, fields
from typing import Any

from secrets_portal.domain import strict_json
from secrets_portal.domain.causes import Cause, Rejected
from secrets_portal.domain.secrets import is_secret_id

VERSION = 1
WAYS = ("text", "json", "key")
REASON_LENGTH = range(10, 501)
KEY_NAME_LENGTH = 512
_UUID4 = re.compile(r"[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}")


@dataclass(frozen=True)
class Context:
    change_id: str
    user: str
    account: str
    secret: str
    way: str
    key_name: str | None
    expected_version: str | None
    reason: str
    key_id: str


_NAMES = {"v", *(field.name for field in fields(Context))}


def _is_text(value: Any) -> bool:
    """A string that can be stored and sent: a lone surrogate cannot."""
    if not isinstance(value, str):
        return False
    try:
        value.encode()
    except UnicodeError:
        return False
    return True


def _shape_is_right(values: dict[str, Any]) -> bool:
    way, key_name, version = values["way"], values["key_name"], values["expected_version"]
    required = ("change_id", "user", "account", "secret", "key_id")
    return (
        type(values["v"]) is int
        and values["v"] == VERSION
        and all(_is_text(values[name]) and values[name] for name in required)
        and way in WAYS
        and (_is_text(key_name) and len(key_name) <= KEY_NAME_LENGTH if way == "key" else key_name is None)
        # A secret without value admits only the ways that replace everything.
        and ((_is_text(version) and version != "") or (version is None and way != "key"))
        and _UUID4.fullmatch(values["change_id"]) is not None
    )


def _document(text: str) -> dict[str, Any]:
    try:
        document = strict_json.load(text)
    except strict_json.NotJsonError:
        document = None
    if not isinstance(document, dict) or not document.keys() <= _NAMES or not _NAMES - {"reason"} <= document.keys():
        raise Rejected(Cause.BAD_REQUEST)
    return document


def parse_context(text: str) -> Context:
    values = _document(text)
    if not _shape_is_right(values):
        raise Rejected(Cause.BAD_REQUEST)
    reason = values.get("reason")
    if reason is None or reason == "":
        raise Rejected(Cause.REASON_INVALID)
    if not _is_text(reason):
        raise Rejected(Cause.BAD_REQUEST)
    if len(reason) not in REASON_LENGTH:
        raise Rejected(Cause.REASON_INVALID)
    return Context(**{name: values[name] for name in _NAMES - {"v"}})


def readable_fields(text: str | None) -> dict[str, str]:
    """The fields of a context, valid or not, that can be recorded: each one by its own rule and length."""
    try:
        values = strict_json.load(text) if text else None
    except strict_json.NotJsonError:
        values = None
    if not isinstance(values, dict):
        return {}
    rules: dict[str, Callable[[str], bool]] = {
        "change_id": lambda value: _UUID4.fullmatch(value) is not None,
        "account": lambda value: 0 < len(value) <= 64,
        "secret": is_secret_id,
        "way": lambda value: value in WAYS,
        "key_name": lambda value: len(value) <= KEY_NAME_LENGTH,
        "expected_version": lambda value: 0 < len(value) <= 64,
        "reason": lambda value: len(value) in REASON_LENGTH,
        "key_id": lambda value: 0 < len(value) <= 64,
    }
    found = {}
    for name, rule in rules.items():
        value = values.get(name)
        if isinstance(value, str) and _is_text(value) and rule(value):
            found[name] = value
    return found


def require_user(context: Context, sub: str) -> None:
    """The envelope of one person is not accepted with the token of another."""
    if context.user != sub:
        raise Rejected(Cause.ALTERED)

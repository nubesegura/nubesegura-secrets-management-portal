"""Rules of the new value and the change of one key. No error has any content of a secret."""

import json
import re
from typing import Any

from secrets_portal.domain import strict_json
from secrets_portal.domain.causes import Cause, Rejected

MAX_BYTES = 65_536
_SPACE = re.compile(r"[ \t\n\r]*")


def _number(_: str) -> int:
    # Only the type of a number matters, and its written form stays in the text.
    return 0


_SCANNER = json.JSONDecoder(parse_int=_number, parse_float=_number)


def _require_size(value: str) -> None:
    if len(value.encode()) > MAX_BYTES:
        raise Rejected(Cause.TOO_LARGE)


def _json_object(document: str, not_json: Cause) -> dict[str, Any]:
    try:
        value = strict_json.load(document, number=_number)
    except strict_json.NotJsonError:
        cause = not_json
    else:
        if isinstance(value, dict):
            return value
        cause = Cause.NOT_JSON_OBJECT
    raise Rejected(cause)


def check_new_value(way: str, value: str) -> None:
    if not value:
        raise Rejected(Cause.EMPTY_VALUE)
    _require_size(value)
    if way == "json":
        _json_object(value, Cause.INVALID_JSON)


def _after_space(document: str, index: int) -> int:
    match = _SPACE.match(document, index)
    return match.end() if match else index


def _value_span(document: str, key_name: str) -> tuple[int, int]:
    """Where the value of a first level key is written, in a document already accepted as an object."""
    index = _after_space(document, _after_space(document, 0) + 1)
    while document[index] != "}":
        name, index = _SCANNER.raw_decode(document, index)
        start = _after_space(document, _after_space(document, index) + 1)
        _, end = _SCANNER.raw_decode(document, start)
        if name == key_name:
            return start, end
        index = _after_space(document, end)
        if document[index] == ",":
            index = _after_space(document, index + 1)
    raise Rejected(Cause.KEY_NOT_FOUND)


def change_one_key(current: str, key_name: str, value: str) -> str:
    """Return the current document with only the text of one key replaced; the rest stays as written."""
    check_new_value("key", value)
    document = _json_object(current, Cause.NOT_JSON_OBJECT)
    if key_name not in document:
        raise Rejected(Cause.KEY_NOT_FOUND)
    if not isinstance(document[key_name], str):
        raise Rejected(Cause.KEY_NOT_TEXT)
    start, end = _value_span(current, key_name)
    changed = current[:start] + json.dumps(value, ensure_ascii=False) + current[end:]
    _require_size(changed)
    return changed

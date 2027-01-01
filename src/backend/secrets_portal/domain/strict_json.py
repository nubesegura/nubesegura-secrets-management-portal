"""JSON as the portal accepts it: no repeated names and no constants outside the standard."""

import json
from collections.abc import Callable
from typing import Any


class NotJsonError(Exception):
    """The text is not accepted. It carries nothing of it: the errors of the parser quote the document."""


def _unique(pairs: list[tuple[str, Any]]) -> dict[str, Any]:
    names = dict(pairs)
    if len(names) != len(pairs):
        raise ValueError("repeated name")
    return names


def _refuse(_: str) -> None:
    raise ValueError("constant")


def load(document: str, *, number: Callable[[str], Any] | None = None) -> Any:
    """`number` replaces the conversion of every number, which has a limit of digits."""
    try:
        return json.loads(
            document, object_pairs_hook=_unique, parse_constant=_refuse, parse_int=number, parse_float=number
        )
    except ValueError, RecursionError:
        pass
    # Raised outside the handler, so that the error of the parser is not kept with this one.
    raise NotJsonError

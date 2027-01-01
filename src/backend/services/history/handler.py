"""Entrypoint of the history function."""

import os
from collections.abc import Mapping
from typing import Any

from secrets_portal.config.history import build_history

_app = build_history(os.environ)


def lambda_handler(event: Mapping[str, Any], context: object) -> dict[str, Any]:
    return _app(event)

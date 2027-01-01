"""Entrypoint of the change function."""

import os
from collections.abc import Mapping
from typing import Any

from secrets_portal.config.change import build_change

_app = build_change(os.environ)


def lambda_handler(event: Mapping[str, Any], context: object) -> dict[str, Any]:
    return _app(event)

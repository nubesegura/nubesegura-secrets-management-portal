"""Entrypoint of the change function."""

import os
from collections.abc import Mapping
from typing import Any

from secrets_portal.config.change import build_change

_app = build_change(os.environ)


def lambda_handler(event: Mapping[str, Any], context: Any) -> dict[str, Any]:
    # The clock of Lambda: it includes everything already spent in this invocation.
    return _app(event, lambda: context.get_remaining_time_in_millis() / 1000)

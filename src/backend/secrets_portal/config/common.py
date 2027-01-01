"""Composition shared by the functions: settings, logs, authorization and the closed door."""

import logging
import time
from collections.abc import Callable, Mapping
from typing import Any

from secrets_portal.adapters.inbound.api import App, Response, TimeLeft, error
from secrets_portal.adapters.outbound.identity_store import IdentityStoreDirectory, create_client
from secrets_portal.application.ports.identity import IdentityDirectory
from secrets_portal.application.use_cases.authorize import Authorizer
from secrets_portal.config.observability import configure_logging
from secrets_portal.config.settings import ConfigurationError, Settings, load_settings, log_level


def build(
    environ: Mapping[str, str],
    wire: Callable[[Settings, Authorizer], App],
    directory: IdentityDirectory | None,
    *,
    enters_accounts: bool = False,
) -> App:
    """Wire a function; with a wrong configuration it answers 500 and nothing else."""
    configure_logging(log_level(environ))
    try:
        settings = load_settings(environ, enters_accounts=enters_accounts)
    except ConfigurationError as failure:
        logging.getLogger("secrets_portal.config").error("configuration_error", extra={"reason": str(failure)})

        def closed(event: Mapping[str, Any], time_left: TimeLeft | None = None) -> Response:
            return error(500, "internal_error", event)

        return closed
    directory = directory or IdentityStoreDirectory(create_client(), settings.identity_store_id)
    # Wall clock: a monotonic one may stand still while the execution environment is frozen.
    return wire(settings, Authorizer(directory, settings.group_ids, time.time))

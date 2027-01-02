"""Composition of the history function. It must not import anything that reaches a secret."""

import time
from collections.abc import Mapping
from datetime import UTC, datetime

from secrets_portal.adapters.inbound.api import App
from secrets_portal.adapters.inbound.history import history_app
from secrets_portal.adapters.outbound import dynamodb_history, dynamodb_register
from secrets_portal.application.ports.identity import IdentityDirectory
from secrets_portal.application.use_cases.authorize import Authorizer
from secrets_portal.application.use_cases.read_history import ReadHistory
from secrets_portal.application.use_cases.read_register import ReadRegister
from secrets_portal.config.common import build
from secrets_portal.config.settings import Settings


def build_history(
    environ: Mapping[str, str],
    directory: IdentityDirectory | None = None,
    *,
    history: ReadHistory | None = None,
    register: ReadRegister | None = None,
) -> App:
    def wire(settings: Settings, authorizer: Authorizer) -> App:
        read = history or ReadHistory(
            dynamodb_history.DynamoHistory(dynamodb_history.create_client(), settings.records_table),
            clock=lambda: datetime.now(UTC),
            monotonic=time.monotonic,
        )
        entries = register or ReadRegister(
            dynamodb_register.DynamoRegister(dynamodb_register.create_client(), settings.renewals_table),
            clock=lambda: datetime.now(UTC),
            monotonic=time.monotonic,
        )
        return history_app(authorizer, settings.mode, settings.accounts, settings.account_ids, read, entries)

    return build(environ, wire, directory)

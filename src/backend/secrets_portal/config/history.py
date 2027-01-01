"""Composition of the history function. It must not import anything that reaches a secret."""

from collections.abc import Mapping

from secrets_portal.adapters.inbound.api import App
from secrets_portal.adapters.inbound.history import history_app
from secrets_portal.application.ports.identity import IdentityDirectory
from secrets_portal.config.common import build


def build_history(environ: Mapping[str, str], directory: IdentityDirectory | None = None) -> App:
    return build(
        environ, lambda settings, authorizer: history_app(authorizer, settings.mode, settings.accounts), directory
    )

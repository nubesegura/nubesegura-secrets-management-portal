"""Composition of the change function."""

from collections.abc import Mapping

from secrets_portal.adapters.inbound.api import App
from secrets_portal.adapters.inbound.change import change_app
from secrets_portal.application.ports.identity import IdentityDirectory
from secrets_portal.config.common import build


def build_change(environ: Mapping[str, str], directory: IdentityDirectory | None = None) -> App:
    return build(environ, lambda _, authorizer: change_app(authorizer), directory, enters_accounts=True)

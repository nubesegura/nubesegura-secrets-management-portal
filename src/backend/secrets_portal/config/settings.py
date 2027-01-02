"""Environment variables of the functions, checked at cold start."""

import json
import re
from collections.abc import Mapping
from dataclasses import dataclass, field, replace

from secrets_portal.domain.access import GROUP_ACCESS
from secrets_portal.domain.accounts import ACCOUNTS, MODE_SLUGS, Account

LOG_LEVELS = ("DEBUG", "INFO", "WARNING", "ERROR")
ACCOUNT_ID_VARIABLES = {"develop": "DEVELOP_ACCOUNT_ID", "production": "PRODUCTION_ACCOUNT_ID"}
# The function that changes secrets takes the practice account from the ARN of its topic.
PRACTICE_ID_VARIABLE = {"practice": "PRACTICE_ACCOUNT_ID"}


_TOPIC_ARN = re.compile(r"arn:aws:sns:[a-z0-9-]+:[0-9]{12}:[A-Za-z0-9_-]+")


class ConfigurationError(Exception):
    """A variable is missing or wrong. The message names it and never repeats its value."""


@dataclass(frozen=True)
class Settings:
    identity_store_id: str
    group_ids: Mapping[str, str]
    mode: str
    accounts: tuple[Account, ...]
    # By slug; the function that changes secrets has none for practice.
    account_ids: Mapping[str, str] = field(default_factory=dict)
    records_table: str = ""
    renewals_table: str = ""
    # Only for the function that changes secrets.
    key_id: str = ""
    attempts_topic_arn: str = ""


def log_level(environ: Mapping[str, str]) -> str:
    level = environ.get("LOG_LEVEL", "INFO")
    return level if level in LOG_LEVELS else "INFO"


def _required(environ: Mapping[str, str], name: str) -> str:
    value = environ.get(name, "")
    if not value:
        raise ConfigurationError(f"{name} is missing")
    return value


def _group_ids(text: str) -> dict[str, str]:
    try:
        groups = json.loads(text)
    except ValueError, RecursionError:
        groups = None
    complete = (
        isinstance(groups, dict)
        and groups.keys() == GROUP_ACCESS.keys()
        and all(isinstance(value, str) and value for value in groups.values())
        and len(set(groups.values())) == len(groups)
    )
    if not complete:
        raise ConfigurationError("GROUP_IDS must map each listed group to its own ID")
    return dict(groups)


def _accounts(mode: str, text: str) -> tuple[Account, ...]:
    if mode not in MODE_SLUGS:
        raise ConfigurationError(f"MODE must be one of {', '.join(MODE_SLUGS)}")
    slugs = set(text.split(",")) if text else set()
    if not slugs <= MODE_SLUGS[mode] or bool(slugs) != bool(MODE_SLUGS[mode]):
        raise ConfigurationError("ACCOUNT_SLUGS does not match MODE")
    return tuple(account for slug, account in ACCOUNTS.items() if slug in slugs)


def _account_ids(
    environ: Mapping[str, str], accounts: tuple[Account, ...], variables: Mapping[str, str]
) -> dict[str, str]:
    found = {}
    for account in accounts:
        name = variables.get(account.slug)
        if name is None:
            continue
        value = environ.get(name, "")
        if not re.fullmatch(r"[0-9]{12}", value):
            raise ConfigurationError(f"{name} must have 12 digits")
        found[account.slug] = value
    # With one ID twice, a change labelled as Develop would act on Production.
    if len(set(found.values())) != len(found):
        raise ConfigurationError(f"{' and '.join(variables[slug] for slug in found)} must differ")
    return found


def load_settings(environ: Mapping[str, str], *, enters_accounts: bool) -> Settings:
    identity_store_id = environ.get("IDENTITY_STORE_ID", "")
    if not identity_store_id:
        raise ConfigurationError("IDENTITY_STORE_ID is missing")
    mode = environ.get("MODE", "")
    accounts = _accounts(mode, environ.get("ACCOUNT_SLUGS", ""))
    group_ids = _group_ids(environ.get("GROUP_IDS", ""))
    records_table = _required(environ, "RECORDS_TABLE")
    renewals_table = _required(environ, "RENEWALS_TABLE")
    variables = ACCOUNT_ID_VARIABLES if enters_accounts else ACCOUNT_ID_VARIABLES | PRACTICE_ID_VARIABLE
    account_ids = _account_ids(environ, accounts, variables)
    settings = Settings(
        identity_store_id,
        group_ids,
        mode,
        accounts,
        account_ids=account_ids,
        records_table=records_table,
        renewals_table=renewals_table,
    )
    if not enters_accounts:
        return settings
    topic = environ.get("ATTEMPTS_TOPIC_ARN", "")
    # The practice secrets live in the account of the portal, which the ARN of its topic names.
    if not _TOPIC_ARN.fullmatch(topic):
        raise ConfigurationError("ATTEMPTS_TOPIC_ARN must be the ARN of a topic")
    return replace(
        settings,
        key_id=_required(environ, "KEY_ID"),
        attempts_topic_arn=topic,
    )

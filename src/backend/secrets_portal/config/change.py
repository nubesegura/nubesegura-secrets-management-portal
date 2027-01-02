"""Composition of the change function."""

import time
from collections.abc import Callable, Mapping
from datetime import UTC, datetime

from secrets_portal.adapters.inbound.api import App
from secrets_portal.adapters.inbound.change import change_app
from secrets_portal.adapters.outbound import (
    dynamodb_edits,
    dynamodb_records,
    kms_envelope,
    secrets_manager,
    sns_notifier,
)
from secrets_portal.application.ports.accounts import Accounts
from secrets_portal.application.ports.envelope import Envelope
from secrets_portal.application.ports.identity import IdentityDirectory
from secrets_portal.application.ports.notices import Notifier
from secrets_portal.application.ports.records import RecordStore
from secrets_portal.application.ports.register import RegisterStore
from secrets_portal.application.use_cases.authorize import Authorizer
from secrets_portal.application.use_cases.change_secret import ChangeSecret
from secrets_portal.application.use_cases.edit_register import EditRegister
from secrets_portal.application.use_cases.move_date import MoveDate
from secrets_portal.application.use_cases.read_secrets import ReadSecrets
from secrets_portal.config.common import build
from secrets_portal.config.settings import Settings

# The names that the design and the template fix.
ACCOUNT_ROLE = "iamr-useast2-accounts-secretswriter-org"
PRACTICE_ROLE = "iamr-useast2-secretsportal-practice-org"


def role_arns(settings: Settings) -> dict[str, str]:
    """The role of each connected account."""
    own_account = settings.attempts_topic_arn.split(":")[4]
    found = {}
    for account in settings.accounts:
        if account.slug == "practice":
            found[account.slug] = f"arn:aws:iam::{own_account}:role/{PRACTICE_ROLE}"
        else:
            found[account.slug] = f"arn:aws:iam::{settings.account_ids[account.slug]}:role/{ACCOUNT_ROLE}"
    return found


def build_change(
    environ: Mapping[str, str],
    directory: IdentityDirectory | None = None,
    *,
    envelope: Envelope | None = None,
    accounts: Accounts | None = None,
    records: RecordStore | None = None,
    notifier: Notifier | None = None,
    register: RegisterStore | None = None,
    clock: Callable[[], datetime] = lambda: datetime.now(UTC),
) -> App:
    def wire(settings: Settings, authorizer: Authorizer) -> App:
        opener = envelope or kms_envelope.KmsEnvelope(kms_envelope.create_client(), settings.key_id)
        targets = accounts or secrets_manager.SecretsAccounts(secrets_manager.create_sts_client(), role_arns(settings))
        store = records or dynamodb_records.DynamoRecords(dynamodb_records.create_client(), settings.records_table)
        entries = register or dynamodb_edits.DynamoEdits(
            dynamodb_edits.create_client(), settings.renewals_table, settings.records_table
        )
        change = ChangeSecret(
            opener,
            targets,
            store,
            notifier or sns_notifier.SnsNotifier(sns_notifier.create_client(), settings.attempts_topic_arn),
            MoveDate(entries),
            practice=settings.mode == "practice",
            monotonic=time.monotonic,
        )
        edit = EditRegister(
            entries,
            store,
            targets,
            connected=frozenset(account.slug for account in settings.accounts),
            clock=clock,
        )
        return change_app(authorizer, ReadSecrets(targets, opener), change, edit)

    return build(environ, wire, directory, enters_accounts=True)

"""The target accounts: one role session per request, limited by a session policy, on Secrets Manager."""

import json
import logging
import time
import uuid
from collections.abc import Callable, Mapping
from typing import Any

from botocore.exceptions import BotoCoreError, ClientError

from secrets_portal.adapters.outbound import clients
from secrets_portal.application.ports.accounts import WriteError
from secrets_portal.domain.accounts import REGION
from secrets_portal.domain.causes import Cause, Failed, Rejected
from secrets_portal.domain.secrets import CURRENT, TAG_KEY, TAG_VALUE, SecretState

PENDING = "SECRETS_PORTAL_PENDING"
SESSION_SECONDS = 900
LIST_LIMIT = 1000
LIST_SECONDS = 2.5
PAGE_SIZE = 100
# A page can come with fewer secrets than asked, also with none.
MAX_PAGES = 30
_NOT_AVAILABLE = ("AccessDeniedException", "ResourceNotFoundException")
_KEY_CODES = ("DecryptionFailure", "EncryptionFailure", "KMSAccessDeniedException")
# Answers that say AWS did nothing. Any other failure of a write leaves a doubt.
_REFUSALS = (
    "AccessDeniedException",
    "DecryptionFailure",
    "EncryptionFailure",
    "InvalidParameterException",
    "InvalidRequestException",
    "KMSAccessDeniedException",
    "LimitExceededException",
    "ResourceExistsException",
    "ResourceNotFoundException",
    "ThrottlingException",
)

_log = logging.getLogger("secrets_portal.accounts")


def create_sts_client() -> Any:
    # Asking for a session again changes nothing.
    return clients.client("sts", attempts=2)


def create_secrets_client(credentials: Mapping[str, str]) -> Any:
    # One attempt: the only repetitions of a write are those of the decision table.
    return clients.client(
        "secretsmanager",
        region_name=REGION,
        aws_access_key_id=credentials["AccessKeyId"],
        aws_secret_access_key=credentials["SecretAccessKey"],
        aws_session_token=credentials["SessionToken"],
    )


def _log_code(operation: str, error: BotoCoreError | ClientError) -> str:
    code = clients.code_of(error)
    _log.warning("account_call_failed", extra={"reason": operation, "error": code})
    return code


def _key_denied(error: BotoCoreError | ClientError) -> bool:
    if not isinstance(error, ClientError):
        return False
    # The message is only searched, never kept: Secrets Manager reports a denied KMS key as access denied.
    message = str(error.response.get("Error", {}).get("Message", "")).lower()
    return clients.code_of(error) in _KEY_CODES or "kms" in message


def _failed(operation: str, error: BotoCoreError | ClientError) -> Failed:
    _log_code(operation, error)
    if _key_denied(error):
        return Failed(Cause.ENCRYPTION_KEY_DENIED)
    return Failed(Cause.AWS_ERROR if isinstance(error, ClientError) else Cause.ACCOUNT_NOT_AVAILABLE)


def _state(item: Mapping[str, Any]) -> SecretState:
    return SecretState(
        secret=str(item["ARN"]).split(":secret:", 1)[-1],
        name=item["Name"],
        description=item.get("Description"),
        last_changed=item.get("LastChangedDate"),
        tags={tag["Key"]: tag.get("Value", "") for tag in item.get("Tags", ()) if "Key" in tag},
        rotation_enabled=bool(item.get("RotationEnabled")),
        owning_service=item.get("OwningService"),
        primary_region=item.get("PrimaryRegion"),
        deleted="DeletedDate" in item,
        versions={version: tuple(stages) for version, stages in item.get("VersionIdsToStages", {}).items()},
    )


def _policy(*statements: dict[str, Any]) -> str:
    return json.dumps({"Version": "2012-10-17", "Statement": list(statements)}, separators=(",", ":"))


class _Session:
    def __init__(self, client: Any, arn: str) -> None:
        self._client = client
        self._arn = arn

    def describe(self) -> SecretState:
        try:
            return _state(self._client.describe_secret(SecretId=self._arn))
        except ClientError as error:
            # AWS answers the same for a missing tag and for a missing secret.
            if clients.code_of(error) in _NOT_AVAILABLE:
                raise Rejected(Cause.SECRET_NOT_AVAILABLE) from error
            raise _failed("describe", error) from error
        except BotoCoreError as error:
            raise _failed("describe", error) from error

    def read(self, version_id: str) -> str | None:
        try:
            # The role only allows the read that asks for the current label.
            answer = self._client.get_secret_value(SecretId=self._arn, VersionId=version_id, VersionStage=CURRENT)
        except ClientError as error:
            if clients.code_of(error) == "ResourceNotFoundException":
                raise Rejected(Cause.CHANGED_MEANWHILE) from error
            raise _failed("read", error) from error
        except BotoCoreError as error:
            raise _failed("read", error) from error
        value = answer.get("SecretString")
        return value if isinstance(value, str) else None

    def put(self, version_id: str, value: str) -> None:
        self._write(
            "put",
            self._client.put_secret_value,
            SecretId=self._arn,
            ClientRequestToken=version_id,
            SecretString=value,
            VersionStages=[PENDING],
        )

    def move_current(self, version_id: str, previous: str) -> None:
        self._write(
            "move",
            self._client.update_secret_version_stage,
            SecretId=self._arn,
            VersionStage=CURRENT,
            MoveToVersionId=version_id,
            RemoveFromVersionId=previous,
        )

    def drop_pending(self, version_id: str) -> None:
        try:
            self._client.update_secret_version_stage(
                SecretId=self._arn, VersionStage=PENDING, RemoveFromVersionId=version_id
            )
        except (BotoCoreError, ClientError) as error:
            # The version stays without being current; AWS removes it with a later change.
            _log_code("drop_pending", error)

    def _write(self, operation: str, call: Callable[..., Any], **request: Any) -> None:
        try:
            call(**request)
        except (BotoCoreError, ClientError) as error:
            # The SDK error can repeat the arguments, the value among them: only its code goes on.
            code = _log_code(operation, error)
            cause = Cause.ENCRYPTION_KEY_DENIED if _key_denied(error) else Cause.AWS_ERROR
            refused = isinstance(error, ClientError) and code in _REFUSALS
            failure = WriteError(cause, refused=refused)
        else:
            return
        # Raised outside the handler, so that the SDK error is not kept with it.
        raise failure


class SecretsAccounts:
    def __init__(
        self,
        sts: Any,
        role_arns: Mapping[str, str],
        client_for: Callable[[Mapping[str, str]], Any] = create_secrets_client,
        monotonic: Callable[[], float] = time.monotonic,
    ) -> None:
        """`role_arns` has only the connected accounts."""
        self._sts = sts
        self._roles = role_arns
        self._client_for = client_for
        self._monotonic = monotonic

    def list_secrets(self, account: str, source_identity: str) -> tuple[list[SecretState], bool]:
        # AWS accepts only "*" for the list.
        statement = {"Effect": "Allow", "Action": "secretsmanager:ListSecrets", "Resource": "*"}
        client = self._enter(account, source_identity, f"sp-read-{uuid.uuid4().hex}", _policy(statement))
        filters = [{"Key": "tag-key", "Values": [TAG_KEY]}, {"Key": "tag-value", "Values": [TAG_VALUE]}]
        request: dict[str, Any] = {"Filters": filters, "MaxResults": PAGE_SIZE}
        deadline = self._monotonic() + LIST_SECONDS
        states: list[SecretState] = []
        for _ in range(MAX_PAGES):
            try:
                page = client.list_secrets(**request)
            except (BotoCoreError, ClientError) as error:
                _log_code("list", error)
                raise Failed(Cause.ACCOUNT_NOT_AVAILABLE) from error
            states += [_state(item) for item in page.get("SecretList", ())]
            token = page.get("NextToken")
            if len(states) > LIST_LIMIT or (token and self._monotonic() >= deadline):
                break
            if not token:
                return states, True
            request["NextToken"] = token
        return states[:LIST_LIMIT], False

    def open(
        self, account: str, secret: str, *, source_identity: str, session_name: str, write: bool, read_value: bool
    ) -> _Session:
        role = self._role(account)
        account_id = role.split(":")[4]
        arn = f"arn:aws:secretsmanager:{REGION}:{account_id}:secret:{secret}"
        actions = ["secretsmanager:DescribeSecret"]
        if write:
            actions += ["secretsmanager:PutSecretValue", "secretsmanager:UpdateSecretVersionStage"]
        if read_value:
            actions.append("secretsmanager:GetSecretValue")
        statements: list[dict[str, Any]] = [{"Effect": "Allow", "Action": actions, "Resource": arn}]
        if write:
            # For a secret with its own key: the session would otherwise lose what the role allows.
            statements.append(
                {
                    "Effect": "Allow",
                    "Action": ["kms:Decrypt", "kms:GenerateDataKey"],
                    "Resource": f"arn:aws:kms:{REGION}:{account_id}:key/*",
                    "Condition": {"StringEquals": {"kms:ViaService": f"secretsmanager.{REGION}.amazonaws.com"}},
                }
            )
        return _Session(self._enter(account, source_identity, session_name, _policy(*statements)), arn)

    def _role(self, account: str) -> str:
        role = self._roles.get(account)
        if role is None:
            raise Failed(Cause.ACCOUNT_NOT_AVAILABLE)
        return role

    def _enter(self, account: str, source_identity: str, session_name: str, policy: str) -> Any:
        try:
            answer = self._sts.assume_role(
                RoleArn=self._role(account),
                RoleSessionName=session_name,
                SourceIdentity=source_identity,
                DurationSeconds=SESSION_SECONDS,
                Policy=policy,
            )
        except (BotoCoreError, ClientError) as error:
            _log_code("assume_role", error)
            raise Failed(Cause.ACCOUNT_NOT_AVAILABLE) from error
        return self._client_for(answer["Credentials"])

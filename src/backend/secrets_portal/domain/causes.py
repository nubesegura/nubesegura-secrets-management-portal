"""Results and causes of an attempt. An error carries its cause as the only text."""

from enum import StrEnum


class Result(StrEnum):
    CHANGED = "changed"
    REJECTED = "rejected"
    FAILED = "failed"
    UNKNOWN = "unknown"


class Cause(StrEnum):
    # Rejected.
    NOT_ALLOWED = "not_allowed"
    ACCESS_NOT_VERIFIED = "access_not_verified"
    BAD_REQUEST = "bad_request"
    ALTERED = "altered"
    KEY_CHANGED = "key_changed"
    SECRET_NOT_AVAILABLE = "secret_not_available"  # noqa: S105 - a cause code, not a password
    NOT_CHANGEABLE = "not_changeable"
    CHANGED_MEANWHILE = "changed_meanwhile"
    KEY_NOT_FOUND = "key_not_found"
    KEY_NOT_TEXT = "key_not_text"
    NOT_JSON_OBJECT = "not_json_object"
    INVALID_JSON = "invalid_json"
    REASON_INVALID = "reason_invalid"
    EMPTY_VALUE = "empty_value"
    TOO_LARGE = "too_large"
    REPEATED_ID = "repeated_id"
    # Failed.
    ACCOUNT_NOT_AVAILABLE = "account_not_available"
    ENCRYPTION_KEY_DENIED = "encryption_key_denied"
    AWS_ERROR = "aws_error"
    NO_TIME = "no_time"
    INTERNAL_ERROR = "internal_error"
    # Unknown.
    NOT_CONFIRMED = "not_confirmed"
    IN_PROGRESS = "in_progress"
    RESULT_NOT_RECORDED = "result_not_recorded"


class AttemptError(Exception):
    def __init__(self, cause: Cause) -> None:
        super().__init__(cause.value)
        self.cause = cause


class Rejected(AttemptError):
    """The request does not meet a rule. Nothing was written."""


class Failed(AttemptError):
    """Something that the portal needs did not work. Nothing was written."""

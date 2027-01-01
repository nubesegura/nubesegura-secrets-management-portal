"""Which secrets the portal shows and which of them it changes."""

import re
from collections.abc import Mapping
from dataclasses import dataclass, field
from datetime import datetime

TAG_KEY = "secrets-portal"
TAG_VALUE = "enabled"
CURRENT = "AWSCURRENT"
PREVIOUS = "AWSPREVIOUS"
# The name (512 at most) with the suffix that AWS adds. No character with a meaning in an IAM policy passes.
_SECRET_ID = re.compile(r"[A-Za-z0-9/_+=.@!-]{1,519}")


@dataclass(frozen=True)
class SecretState:
    # Name with the suffix of AWS, as in its ARN.
    secret: str
    name: str
    description: str | None = None
    last_changed: datetime | None = None
    tags: Mapping[str, str] = field(default_factory=dict)
    rotation_enabled: bool = False
    owning_service: str | None = None
    primary_region: str | None = None
    deleted: bool = False
    # Stages by version ID. Only when the secret was described.
    versions: Mapping[str, tuple[str, ...]] = field(default_factory=dict)

    @property
    def current_version(self) -> str | None:
        return next((version for version, stages in self.versions.items() if CURRENT in stages), None)

    @property
    def is_shown(self) -> bool:
        return is_enabled(self.tags) and not self.deleted

    def why_not(self, region: str) -> str | None:
        return why_not(
            region=region,
            rotation_enabled=self.rotation_enabled,
            owning_service=self.owning_service,
            primary_region=self.primary_region,
        )


def is_secret_id(text: str) -> bool:
    return _SECRET_ID.fullmatch(text) is not None


def is_enabled(tags: Mapping[str, str]) -> bool:
    """The exact key and value: the filter of AWS also admits longer ones."""
    return tags.get(TAG_KEY) == TAG_VALUE


def why_not(
    *, region: str, rotation_enabled: bool = False, owning_service: str | None = None, primary_region: str | None = None
) -> str | None:
    """Return why an enabled secret is not changeable, or None when it is."""
    if rotation_enabled:
        return "rotates"
    if owning_service:
        return "managed"
    if primary_region and primary_region != region:
        return "replica"
    return None

"""The accounts the portal knows and which of them each mode connects."""

from dataclasses import dataclass

# The only Region of the portal and of the secrets that it changes.
REGION = "us-east-2"


@dataclass(frozen=True)
class Account:
    slug: str
    name: str
    environment: str


ACCOUNTS = {
    account.slug: account
    for account in (
        Account("practice", "Practice", "practice"),
        Account("develop", "Develop", "development"),
        Account("production", "Production", "production"),
    )
}

# The slugs each mode can connect. Practice and real accounts never mix.
MODE_SLUGS = {
    "none": frozenset[str](),
    "practice": frozenset({"practice"}),
    "accounts": frozenset({"develop", "production"}),
}

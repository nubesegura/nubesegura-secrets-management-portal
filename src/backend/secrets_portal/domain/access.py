"""The access table of the portal: an explicit allow list of Identity Center groups."""

from collections.abc import Iterable
from enum import IntEnum


class Access(IntEnum):
    NONE = 0
    AUDITOR = 1
    SECOPS = 2


GROUP_ACCESS = {"SecOps": Access.SECOPS, "Auditor": Access.AUDITOR}


def access_of(groups: Iterable[str]) -> Access:
    """Return the highest access among the groups; a group that is not listed gives none."""
    return max((GROUP_ACCESS.get(group, Access.NONE) for group in groups), default=Access.NONE)

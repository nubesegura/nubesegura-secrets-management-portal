"""Decide the access of a user from the live groups, with a short bounded memory for the reads."""

from collections.abc import Callable, Mapping
from dataclasses import dataclass

from secrets_portal.application.ports.identity import IdentityDirectory
from secrets_portal.domain.access import Access, access_of

CACHE_SECONDS = 300
CACHE_ENTRIES = 1000


@dataclass(frozen=True)
class Decision:
    access: Access
    # The Identity Store ID, when the directory has the exact user name; also for a refused user.
    user_id: str | None = None


class Authorizer:
    def __init__(
        self,
        directory: IdentityDirectory,
        group_ids: Mapping[str, str],
        clock: Callable[[], float],
        max_entries: int = CACHE_ENTRIES,
    ) -> None:
        self._directory = directory
        self._groups = {group_id: name for name, group_id in group_ids.items()}
        self._clock = clock
        self._max_entries = max_entries
        self._cache: dict[str, tuple[float, Decision]] = {}

    def remembered(self, user_name: str) -> Decision:
        """Return a decision of at most five minutes ago. A failure is raised, never remembered."""
        now = self._clock()
        cached = self._cache.get(user_name)
        # A clock that went back before the decision makes the entry useless, not longer.
        if cached is not None and cached[0] <= now < cached[0] + CACHE_SECONDS:
            return cached[1]
        decision = self.decide(user_name)
        if len(self._cache) >= self._max_entries:
            del self._cache[next(iter(self._cache))]
        self._cache[user_name] = (now, decision)
        return decision

    def decide(self, user_name: str) -> Decision:
        """Return what the directory says now, for the exact user name."""
        user = self._directory.find_user(user_name, list(self._groups))
        # What was remembered is older than this answer: a refused change must not leave reads open.
        self._cache.pop(user_name, None)
        # A directory that ignores case must not turn one user name into another.
        if user is None or user.user_name != user_name:
            return Decision(Access.NONE)
        if not user.enabled:
            return Decision(Access.NONE, user.user_id)
        access = access_of(self._groups[group_id] for group_id in user.group_ids if group_id in self._groups)
        return Decision(access, user.user_id)

"""Who sends the email of an attempt."""

from typing import Protocol

from secrets_portal.domain.notice import Notice


class Notifier(Protocol):
    def send(self, notice: Notice) -> bool:
        """Return whether it was accepted for delivery. Never raises: the result of the change does not change."""

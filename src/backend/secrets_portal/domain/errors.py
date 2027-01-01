"""Failures of the portal. Their messages never carry data of a request or text of an SDK error."""


class IdentityUnavailableError(Exception):
    """The groups of the user could not be read. The message is a code."""

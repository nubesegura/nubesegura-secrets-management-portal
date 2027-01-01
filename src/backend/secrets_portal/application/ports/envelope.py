"""Opening the envelope that the browser sends."""

from dataclasses import dataclass
from typing import Protocol


@dataclass(frozen=True)
class PublicKey:
    key_id: str
    # SPKI, DER.
    spki: bytes


class Envelope(Protocol):
    def public_key(self) -> PublicKey:
        """Raise Failed when the key service does not answer."""

    def open(self, *, key_id: str, wrapped_key: bytes, iv: bytes, ciphertext: bytes, aad: bytes) -> str:
        """Return the value. Raise Rejected when the envelope is not accepted, Failed when it cannot be opened."""

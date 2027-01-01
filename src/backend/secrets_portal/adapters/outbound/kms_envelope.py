"""The envelope: the AES key wrapped with the RSA key of KMS, and the value under AES-256-GCM."""

import logging
from typing import Any

from botocore.exceptions import BotoCoreError, ClientError
from cryptography.exceptions import InvalidTag
from cryptography.hazmat.primitives.ciphers.aead import AESGCM

from secrets_portal.adapters.outbound import clients
from secrets_portal.application.ports.envelope import PublicKey
from secrets_portal.domain.causes import Cause, Failed, Rejected

ALGORITHM = "RSAES_OAEP_SHA_256"
WRAPPED_KEY_BYTES = 384
IV_BYTES = 12
AES_KEY_BYTES = 32
# The answers that mean "this was not wrapped with this key".
_NOT_OURS = ("InvalidCiphertextException", "IncorrectKeyException")

_log = logging.getLogger("secrets_portal.envelope")


def create_client() -> Any:
    # Both calls only read, so one more attempt is safe.
    return clients.client("kms", attempts=2)


def _failure(error: BotoCoreError | ClientError) -> Failed:
    _log.error("key_service_failed", extra={"error": clients.code_of(error)})
    return Failed(Cause.AWS_ERROR)


class KmsEnvelope:
    def __init__(self, client: Any, key: str) -> None:
        """`key` is the alias of the portal's key."""
        self._client = client
        self._key = key

    def public_key(self) -> PublicKey:
        try:
            answer = self._client.get_public_key(KeyId=self._key)
        except (BotoCoreError, ClientError) as error:
            raise _failure(error) from error
        # AWS answers the ARN; only the key ID leaves the function.
        return PublicKey(str(answer["KeyId"]).rsplit("/", 1)[-1], bytes(answer["PublicKey"]))

    def open(self, *, key_id: str, wrapped_key: bytes, iv: bytes, ciphertext: bytes, aad: bytes) -> str:
        if len(wrapped_key) != WRAPPED_KEY_BYTES or len(iv) != IV_BYTES:
            raise Rejected(Cause.BAD_REQUEST)
        # Asked each time: the alias can have moved to a new key since the form was opened.
        if key_id != self.public_key().key_id:
            raise Rejected(Cause.KEY_CHANGED)
        aes_key = self._unwrap(key_id, wrapped_key)
        try:
            value = AESGCM(aes_key).decrypt(iv, ciphertext, aad)
        except InvalidTag as error:
            raise Rejected(Cause.ALTERED) from error
        try:
            return value.decode()
        except UnicodeDecodeError:
            pass
        # Raised outside the handler: the error of the decoder holds the value.
        raise Rejected(Cause.BAD_REQUEST)

    def _unwrap(self, key_id: str, wrapped_key: bytes) -> bytes:
        try:
            answer = self._client.decrypt(KeyId=key_id, CiphertextBlob=wrapped_key, EncryptionAlgorithm=ALGORITHM)
        except ClientError as error:
            if clients.code_of(error) in _NOT_OURS:
                raise Rejected(Cause.ALTERED) from error
            raise _failure(error) from error
        except BotoCoreError as error:
            raise _failure(error) from error
        aes_key = bytes(answer["Plaintext"])
        if len(aes_key) != AES_KEY_BYTES:
            raise Rejected(Cause.ALTERED)
        return aes_key

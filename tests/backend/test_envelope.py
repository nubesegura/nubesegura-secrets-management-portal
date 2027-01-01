"""Opening the envelope: the shared AES case under an RSA key generated here, and a fake KMS."""

import base64
import json
import traceback
from pathlib import Path
from typing import Any

import pytest
from botocore.exceptions import ClientError, ReadTimeoutError
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import padding, rsa
from cryptography.hazmat.primitives.ciphers.aead import AESGCM

from secrets_portal.adapters.outbound.kms_envelope import KmsEnvelope, create_client
from secrets_portal.domain.causes import Failed, Rejected

CASE = json.loads((Path(__file__).parents[1] / "cases" / "envelope.json").read_text(encoding="utf-8"))
OAEP = padding.OAEP(mgf=padding.MGF1(hashes.SHA256()), algorithm=hashes.SHA256(), label=None)
KEY = rsa.generate_private_key(public_exponent=65537, key_size=3072)
AES_KEY = base64.b64decode(CASE["fake_aes_key_base64"])
KEY_ID = "00000000-0000-4000-8000-000000000003"
ARN = f"arn:aws:kms:us-east-2:111111111111:key/{KEY_ID}"


class Kms:
    def __init__(self, failure: Exception | None = None) -> None:
        self.failure = failure

    def get_public_key(self, **request: Any) -> dict[str, Any]:
        der = KEY.public_key().public_bytes(serialization.Encoding.DER, serialization.PublicFormat.SubjectPublicKeyInfo)
        return {"KeyId": ARN, "PublicKey": der}

    def decrypt(self, **request: Any) -> dict[str, Any]:
        assert request["EncryptionAlgorithm"] == "RSAES_OAEP_SHA_256"
        if self.failure:
            raise self.failure
        try:
            return {"Plaintext": KEY.decrypt(request["CiphertextBlob"], OAEP)}
        except ValueError:
            raise ClientError({"Error": {"Code": "InvalidCiphertextException"}}, "Decrypt") from None


def open_case(kms: Kms | None = None, **changes: Any) -> str:
    inputs = {
        "key_id": KEY_ID,
        "wrapped_key": KEY.public_key().encrypt(AES_KEY, OAEP),
        "iv": base64.b64decode(CASE["iv"]),
        "ciphertext": base64.b64decode(CASE["ciphertext"]),
        "aad": CASE["context"].encode(),
    } | changes
    return KmsEnvelope(kms or Kms(), "alias/fake").open(**inputs)


def test_shared_case_and_public_key() -> None:
    assert open_case() == CASE["plaintext"]
    public = KmsEnvelope(Kms(), "alias/fake").public_key()
    assert public.key_id == KEY_ID
    assert serialization.load_der_public_key(public.spki) == KEY.public_key()


def flipped(data: bytes) -> bytes:
    return bytes([data[0] ^ 1]) + data[1:]


def replaced(case: dict[str, str]) -> dict[str, bytes]:
    """The inputs that an altered case of the shared file replaces."""
    changes: dict[str, bytes] = {name: base64.b64decode(case[name]) for name in ("iv", "ciphertext") if name in case}
    if "context" in case:
        changes["aad"] = case["context"].encode()
    return changes


@pytest.mark.parametrize(
    ("changes", "cause"),
    [
        *[pytest.param(replaced(case), case["code"], id=case["name"]) for case in CASE["altered"]],
        ({"wrapped_key": flipped(KEY.public_key().encrypt(AES_KEY, OAEP))}, "altered"),
        ({"wrapped_key": KEY.public_key().encrypt(bytes(16), OAEP)}, "altered"),
        ({"key_id": "another-key"}, "key_changed"),
        ({"wrapped_key": b"short"}, "bad_request"),
        ({"iv": bytes(16)}, "bad_request"),
    ],
)
def test_rejected(changes: dict[str, Any], cause: str) -> None:
    with pytest.raises(Rejected) as rejection:
        open_case(**changes)
    assert rejection.value.cause == cause


def test_a_value_that_is_not_utf_8_does_not_reach_the_error() -> None:
    marked = b"MARKED-fake-value\xff"
    sealed = AESGCM(AES_KEY).encrypt(base64.b64decode(CASE["iv"]), marked, CASE["context"].encode())
    with pytest.raises(Rejected) as rejection:
        open_case(ciphertext=sealed)
    assert rejection.value.cause == "bad_request"
    assert rejection.value.__context__ is None
    assert "MARKED" not in "".join(traceback.format_exception(rejection.value))


@pytest.mark.parametrize(
    "failure",
    [ClientError({"Error": {"Code": "ThrottlingException"}}, "Decrypt"), ReadTimeoutError(endpoint_url="https://x")],
)
def test_kms_that_does_not_answer_is_a_failure(failure: Exception) -> None:
    with pytest.raises(Failed) as error:
        open_case(Kms(failure))
    assert error.value.cause == "aws_error"


def test_client_has_timeouts_and_bounded_attempts(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setenv("AWS_DEFAULT_REGION", "us-east-2")
    config = create_client().meta.config
    assert (config.connect_timeout, config.read_timeout, config.retries["total_max_attempts"]) == (0.5, 1.5, 2)

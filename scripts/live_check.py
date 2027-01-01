"""Live test of Stage 2, only with practice secrets: simultaneous changes, an altered context and a repeated body.

`PORTAL_URL=https://... python scripts/live_check.py` (requirements-dev.txt): hidden token prompt, only results out.
"""

import base64
import getpass
import json
import os
import sys
import time
import uuid
import warnings
from collections.abc import Callable
from concurrent.futures import ThreadPoolExecutor
from typing import Any
from urllib import parse, request

from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import padding
from cryptography.hazmat.primitives.ciphers.aead import AESGCM

PAIRS = 20
PAUSE_SECONDS = 2.5  # the stage admits one change a second, with peaks of two
REASON = "Live check of the change of practice secrets"
OAEP = padding.OAEP(mgf=padding.MGF1(hashes.SHA256()), algorithm=hashes.SHA256(), label=None)
ONE_WINNER = [("changed", None), ("rejected", "changed_meanwhile")]


class Stop(Exception):
    """The run cannot go on. The message has no data of the session or of a secret."""


class _NoRedirect(request.HTTPRedirectHandler):
    def redirect_request(self, *_: Any) -> None:  # a redirect would take the token to another address
        return None


def hidden_token() -> str:
    with warnings.catch_warnings(action="error", category=getpass.GetPassWarning):  # never echo what is typed
        return getpass.getpass("Session token (hidden): ").strip()


class Portal:
    def __init__(self, url: str, ask_token: Callable[[], str]) -> None:
        address = parse.urlsplit(url)
        if address.scheme != "https" and address.hostname not in ("127.0.0.1", "localhost"):
            raise Stop("PORTAL_URL must be an https address.")
        self._url, self._ask, self._opener = url.rstrip("/"), ask_token, request.build_opener(_NoRedirect)
        self._token, self._subject, self._expires = "", "", 0.0

    def refresh(self) -> str:
        if self._expires - time.time() < 60:
            try:
                self._token = self._ask()
                part = self._token.split(".")[1]
                claims = json.loads(base64.urlsafe_b64decode(part + "=" * (-len(part) % 4)))
                self._subject, self._expires = str(claims["sub"]), float(claims["exp"])
            except (getpass.GetPassWarning, IndexError, KeyError, TypeError, ValueError):  # fmt: skip
                raise Stop("No session token could be read.") from None
        return self._subject

    def call(self, path: str, body: dict[str, str] | None = None) -> dict[str, Any]:
        data = None if body is None else json.dumps(body).encode()
        headers = {"Authorization": f"Bearer {self._token}", "Content-Type": "application/json"}
        try:
            with self._opener.open(request.Request(self._url + path, data, headers), timeout=40) as response:  # noqa: S310
                return dict(json.load(response))
        except (OSError, ValueError) as failure:  # an HTTP error has its status in `code`
            status = getattr(failure, "code", "no answer")
            raise Stop(f"Request to {path.split('?')[0]} failed: {status}.") from None


def _form(portal: Portal, secret: str) -> dict[str, Any]:
    return portal.call("/api/secret?" + parse.urlencode({"account": "practice", "secret": secret}))


def _sealed(portal: Portal, form: dict[str, Any], way: str, key_name: str | None, value: str) -> dict[str, str]:
    fields = {"v": 1, "change_id": str(uuid.uuid4()), "user": portal.refresh(), "account": "practice",
        "secret": form["secret"], "way": way, "key_name": key_name, "expected_version": form["expected_version"],
        "reason": REASON, "key_id": form["key_id"]}  # fmt: skip
    context, aes_key, iv = json.dumps(fields, separators=(",", ":")), AESGCM.generate_key(256), os.urandom(12)
    public: Any = serialization.load_der_public_key(base64.b64decode(form["public_key"]))
    parts = {"wrapped_key": public.encrypt(aes_key, OAEP), "iv": iv}
    parts["ciphertext"] = AESGCM(aes_key).encrypt(iv, value.encode(), context.encode())
    return {"context": context} | {name: base64.b64encode(part).decode() for name, part in parts.items()}


def _run(portal: Portal, secrets: list[str], out: Callable[[str], None], pause: Callable[[float], None]) -> int:
    failures = 0

    def send(*bodies: dict[str, str]) -> list[dict[str, Any]]:
        pause(PAUSE_SECONDS)
        with ThreadPoolExecutor(len(bodies)) as pool:
            return list(pool.map(lambda body: portal.call("/api/changes", body), bodies))

    def check(label: str, right: bool, answers: list[dict[str, Any]]) -> None:
        nonlocal failures
        failures += not right
        seen = ", ".join(f"{answer['result']}/{answer['cause']}" for answer in answers)
        out(f"{label}: {'ok' if right else 'FAILED'} ({seen})")

    for number, secret in enumerate(secrets, 1):
        seed = send(_sealed(portal, _form(portal, secret), "json", None, '{"a":"seed","b":"seed"}'))  # keys of our own
        check(f"secret {number} seed", seed[0]["result"] == "changed", seed)
        for pair in range(1, PAIRS + 1):
            form = _form(portal, secret)
            answers = send(*(_sealed(portal, form, "key", name, f"pair {pair}") for name in ("a", "b")))
            outcome = sorted((answer["result"], answer["cause"]) for answer in answers)
            check(f"secret {number} pair {pair}/{PAIRS}", outcome == ONE_WINNER, answers)
            if [result for result, _ in outcome] == ["changed", "changed"]:
                raise Stop("Two winners in one pair: stop here and do not go on with the deployment.")
    form = _form(portal, secrets[0])
    altered = _sealed(portal, form, "text", None, "altered")
    altered["context"] = altered["context"].replace(REASON, REASON + " altered")
    answers = send(altered)
    unchanged = _form(portal, secrets[0])["expected_version"] == form["expected_version"]
    check("altered context", answers[0]["cause"] == "altered" and unchanged, answers)
    body = _sealed(portal, form, "json", None, '{"a":"repeated","b":"repeated"}')
    answers = send(body) + send(body)
    check("repeated body", answers[0] == answers[1] and answers[0]["result"] == "changed", answers)
    return failures


def main(url: str, *, ask_token: Callable[[], str] = hidden_token, ask: Callable[[str], str] = input,
         out: Callable[[str], None] = print, pause: Callable[[float], None] = time.sleep) -> int:  # fmt: skip
    try:
        portal = Portal(url, ask_token)
        portal.refresh()
        session = portal.call("/api/session")
        if session.get("mode") != "practice" or session.get("access") != "secops":
            raise Stop("This runs only in practice mode and as SecOps. Nothing was sent.")
        listed = portal.call("/api/secrets?account=practice")["secrets"]
        secrets = [item["secret"] for item in listed if item["changeable"]]
        if not secrets:
            raise Stop("There is no practice secret to change. Nothing was sent.")
        emails = len(secrets) * (1 + 2 * PAIRS) + 2
        if ask(f"This replaces {len(secrets)} practice secrets and sends {emails} emails. Type yes: ").strip() != "yes":
            raise Stop("Nothing was sent.")
        failures = _run(portal, secrets, out, pause)
    except Stop as stop:
        out(str(stop))
        return 1
    out(f"Finished: {failures} failed checks.")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main(os.environ.get("PORTAL_URL", "")))

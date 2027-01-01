"""Live test of Stage 2, only with practice secrets: simultaneous changes, an altered context and a repeated body.

`PORTAL_URL=https://... python scripts/live_check.py`: hidden token prompt. It prints how to prove the race."""

import base64
import getpass
import json
import os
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
# Only a loser that reached the move logs this: a late request is refused by the version check before it.
COUNT = (
    "aws logs filter-log-events --region us-east-2 --profile YOUR_PROFILE --output json --query 'length(events)' "
    "--log-group-name /aws/lambda/fnc-useast2-secretsportal-change-org --start-time {} --end-time {} "
    """--filter-pattern '{{ $.event = "account_call_failed" && $.reason = "move" }}'"""
)


class Stop(Exception): ...  # the run cannot go on; its message has no data of the session or of a secret


class _NoRedirect(request.HTTPRedirectHandler):
    def redirect_request(self, *_: Any) -> None: ...  # a redirect would leak the token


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
                claims = json.loads(base64.urlsafe_b64decode(self._token.split(".")[1] + "=="))  # spare padding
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
            raise Stop(f"Request to {path.split('?')[0]} failed: {getattr(failure, 'code', 'no answer')}.") from None

    def form(self, secret: str) -> dict[str, Any]:
        return self.call("/api/secret?" + parse.urlencode({"account": "practice", "secret": secret}))


def _sealed(portal: Portal, form: dict[str, Any], way: str, key_name: str | None, value: str) -> dict[str, str]:
    fields = {"v": 1, "change_id": str(uuid.uuid4()), "user": portal.refresh(), "account": "practice",
        "secret": form["secret"], "way": way, "key_name": key_name, "expected_version": form["expected_version"],
        "reason": REASON, "key_id": form["key_id"]}  # fmt: skip
    context, aes_key, iv = json.dumps(fields, separators=(",", ":")), AESGCM.generate_key(256), os.urandom(12)
    public: Any = serialization.load_der_public_key(base64.b64decode(form["public_key"]))
    sealed = AESGCM(aes_key).encrypt(iv, value.encode(), context.encode())
    parts = (("wrapped_key", public.encrypt(aes_key, OAEP)), ("iv", iv), ("ciphertext", sealed))
    return {"context": context} | {name: base64.b64encode(part).decode() for name, part in parts}


def _run(portal: Portal, secrets: list[str], out: Callable[[str], None], pause: Callable[[float], None]) -> int:
    failures = 0

    def send(*bodies: dict[str, str]) -> list[dict[str, Any]]:
        pause(PAUSE_SECONDS)
        with ThreadPoolExecutor(len(bodies)) as pool:
            return list(pool.map(lambda body: portal.call("/api/changes", body), bodies))

    def check(label: str, right: bool, answers: list[dict[str, Any]], good: str = "ok") -> None:
        nonlocal failures
        failures += not right
        out(f"{label}: {good if right else 'FAILED'} ({', '.join(f'{a["result"]}/{a["cause"]}' for a in answers)})")

    for number, secret in enumerate(secrets, 1):
        seed = send(_sealed(portal, portal.form(secret), "json", None, '{"a":"seed","b":"seed"}'))  # keys of our own
        check(f"secret {number} seed", seed[0]["result"] == "changed", seed)
        start, form = int(time.time() * 1000), portal.form(secret)
        for pair in range(1, PAIRS + 1):
            answers = send(*(_sealed(portal, form, "key", name, f"pair {pair}") for name in ("a", "b")))
            outcome = sorted((answer["result"], answer["cause"]) for answer in answers)
            winners = [answer["change_id"] for answer in answers if answer["result"] == "changed"]
            before, form = form["expected_version"], portal.form(secret)  # the winner must have left a new version
            right = outcome == ONE_WINNER and form["expected_version"] != before
            check(f"secret {number} pair {pair}/{PAIRS}", right, answers, "one winner, race not proved")
            if len(winners) > 1:
                raise Stop("Two winners in one pair: stop here and do not go on with the deployment.")
        out(f"secret {number}: wait 2 minutes and count; {PAIRS // 2} to {PAIRS} proves the race, less is not proved:")
        out(COUNT.format(start, int(time.time() * 1000) + 5000))
    form = portal.form(secrets[0])
    altered = _sealed(portal, form, "text", None, "altered")
    altered["context"] = altered["context"].replace(REASON, REASON + " altered")
    answers = send(altered)
    right = answers[0]["cause"] == "altered" and portal.form(secrets[0])["expected_version"] == form["expected_version"]
    check("altered context", right, answers)
    body = _sealed(portal, form, "json", None, '{"a":"repeated","b":"repeated"}')
    answers = send(body) + send(body)
    check("repeated body", answers[0] == answers[1] and answers[0]["result"] == "changed", answers)
    return failures


def main(url: str, *, ask_token: Callable[[], str] = hidden_token, ask: Callable[[str], str] = input,
         out: Callable[[str], None] = print, pause: Callable[[float], None] = time.sleep) -> int:  # fmt: skip
    try:
        portal = Portal(url, ask_token)
        portal.refresh()
        if [portal.call("/api/session").get(name) for name in ("mode", "access")] != ["practice", "secops"]:
            raise Stop("This runs only in practice mode and as SecOps. Nothing was sent.")
        secrets = [i["secret"] for i in portal.call("/api/secrets?account=practice")["secrets"] if i["changeable"]]
        if len(secrets) != 2:
            raise Stop("Both practice secrets must be listed and changeable. Nothing was sent.")
        if ask(f"This replaces 2 practice secrets and sends {2 * (1 + 2 * PAIRS) + 2} emails. Type yes: ") != "yes":
            raise Stop("Nothing was sent.")
        failures = _run(portal, secrets, out, pause)
    except Stop as stop:
        out(str(stop))
        return 1
    out(f"Finished: {failures} failed checks. NOT PROVED until the counts above are seen.")
    return 1 if failures else 2  # never 0: the race is proved outside this script


if __name__ == "__main__":
    raise SystemExit(main(os.environ.get("PORTAL_URL", "")))

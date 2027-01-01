"""The live helper against a local copy of the change function: real encryption, fake AWS."""

import base64
import importlib.util
import json
import threading
import time
from collections.abc import Iterator
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import Any
from urllib.parse import parse_qsl, urlsplit

import pytest
from aws_fakes import TAGS, Secrets, Table, Topic
from conftest import Directory, environment, event
from test_envelope import Kms

from secrets_portal.adapters.outbound.dynamodb_records import DynamoRecords
from secrets_portal.adapters.outbound.kms_envelope import KmsEnvelope
from secrets_portal.adapters.outbound.secrets_manager import SecretsAccounts
from secrets_portal.adapters.outbound.sns_notifier import SnsNotifier
from secrets_portal.config.change import build_change

_SPEC = importlib.util.spec_from_file_location("live_check", Path(__file__).parents[2] / "scripts" / "live_check.py")
assert _SPEC and _SPEC.loader
live_check: Any = importlib.util.module_from_spec(_SPEC)
_SPEC.loader.exec_module(live_check)


def token() -> str:
    claims = json.dumps({"sub": "sub-1", "exp": time.time() + 300}).encode()
    return f"header.{base64.urlsafe_b64encode(claims).decode().rstrip('=')}.signature"


class TwoSecrets:
    """The practice account: two secrets, each one with its versions."""

    def __init__(self) -> None:
        self.items = {name: Secrets() for name in ("demo/one-AbCdEf", "demo/two-AbCdEf")}

    def _of(self, arn: str) -> Secrets:
        return self.items[arn.rsplit(":", 1)[-1]]

    def assume_role(self, **_: Any) -> dict[str, Any]:
        return next(iter(self.items.values())).assume_role()

    def list_secrets(self, **_: Any) -> dict[str, Any]:
        found = [{"ARN": f"arn:x:secret:{name}", "Name": name[:-7], "Tags": TAGS} for name in self.items]
        return {"SecretList": found}

    def describe_secret(self, SecretId: str) -> dict[str, Any]:
        return self._of(SecretId).describe_secret(SecretId)

    def get_secret_value(self, **request: Any) -> dict[str, Any]:
        return self._of(request["SecretId"]).get_secret_value(**request)

    def put_secret_value(self, **request: Any) -> None:
        self._of(request["SecretId"]).put_secret_value(**request)

    def update_secret_version_stage(self, **request: Any) -> None:
        self._of(request["SecretId"]).update_secret_version_stage(**request)


class Server:
    def __init__(self, mode: str) -> None:
        self.aws, self.topic = TwoSecrets(), Topic()
        slugs = "practice" if mode == "practice" else "develop"
        app = build_change(
            environment(MODE=mode, ACCOUNT_SLUGS=slugs),
            Directory(sec=["SecOps"]),
            envelope=KmsEnvelope(Kms(), "alias/fake"),
            accounts=SecretsAccounts(self.aws, {"practice": "arn:aws:iam::1:role/fake"}, lambda _: self.aws),
            records=DynamoRecords(Table(), "table"),
            notifier=SnsNotifier(self.topic, "topic"),
        )
        # The fakes are not thread safe: the requests of a pair are served one after the other.
        lock = threading.Lock()
        self.posts = 0
        server = self

        class Handler(BaseHTTPRequestHandler):
            def _serve(self, method: str) -> None:
                address = urlsplit(self.path)
                request = event(f"{method} {address.path}", query=dict(parse_qsl(address.query)) or None)
                if method == "POST":
                    server.posts += 1
                    request["body"] = self.rfile.read(int(self.headers["Content-Length"])).decode()
                elif address.path == "/api/session":
                    # The session is answered by the other function.
                    self._answer(200, json.dumps({"mode": mode, "access": "secops"}))
                    return
                with lock:
                    response = app(request, lambda: 28.0)
                self._answer(response["statusCode"], response["body"])

            def _answer(self, status: int, body: str) -> None:
                self.send_response(status)
                self.end_headers()
                self.wfile.write(body.encode())

            def do_GET(self) -> None:
                self._serve("GET")

            def do_POST(self) -> None:
                self._serve("POST")

            def log_message(self, *_: Any) -> None:
                pass

        self.http = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        threading.Thread(target=self.http.serve_forever, daemon=True).start()

    def run(self, answer: str = "yes") -> tuple[int, str, str]:
        lines: list[str] = []
        questions: list[str] = []
        session = token()

        def confirm(question: str) -> str:
            questions.append(question)
            return answer

        code = live_check.main(
            f"http://127.0.0.1:{self.http.server_port}",
            ask_token=lambda: session,
            ask=confirm,
            out=lines.append,
            pause=lambda _: None,
        )
        printed = "\n".join(lines + questions)
        assert session not in printed
        return code, printed, session


@pytest.fixture
def practice() -> Iterator[Server]:
    server = Server("practice")
    yield server
    server.http.shutdown()


def test_every_check_passes_against_the_write_path(practice: Server) -> None:
    code, printed, _ = practice.run()
    # The local server serves the two requests one after the other: they never compete.
    assert (code, "FAILED" in printed) == (2, False), printed
    assert "secret 2 pair 20/20: one winner, race not proved" in printed
    assert not [line for line in printed.splitlines() if " pair " in line and ": ok" in line]
    assert printed.count("aws logs filter-log-events") == 2
    assert "NOT PROVED until" in printed
    assert "sends 84 emails" in printed
    assert len(practice.topic.sent) == 84
    assert "seed" not in printed.replace("secret 1 seed", "").replace("secret 2 seed", "")


def test_two_winners_stop_the_run(practice: Server, monkeypatch: pytest.MonkeyPatch) -> None:
    call = live_check.Portal.call

    def careless(self: Any, path: str, body: dict[str, str] | None = None) -> Any:
        if body and '"way":"key"' in body["context"]:
            return {"result": "changed", "cause": None, "change_id": "one"}
        return call(self, path, body)

    monkeypatch.setattr(live_check.Portal, "call", careless)
    code, printed, _ = practice.run()
    assert code == 1
    assert "Two winners" in printed
    assert "pair 2/20" not in printed


def test_both_practice_secrets_are_needed(practice: Server) -> None:
    del practice.aws.items["demo/two-AbCdEf"]
    code, printed, _ = practice.run()
    assert (code, practice.posts) == (1, 0)
    assert "Both practice secrets" in printed


def test_nothing_is_sent_without_the_confirmation(practice: Server) -> None:
    assert practice.run(answer="no")[0] == 1
    assert practice.posts == 0


def test_it_refuses_outside_practice_and_over_plain_http() -> None:
    server = Server("accounts")
    try:
        code, printed, _ = server.run()
        assert (code, server.posts) == (1, 0)
        assert "practice mode" in printed
    finally:
        server.http.shutdown()
    printed_lines: list[str] = []
    assert live_check.main("http://portal.example.com", ask_token=token, out=printed_lines.append) == 1
    assert printed_lines == ["PORTAL_URL must be an https address."]

"""Routes of the two functions, from the event to the answer and the logs."""

import importlib
import json
import logging
from typing import Any

import pytest
from conftest import Directory, body, closed_change, environment, event

from secrets_portal.config.change import build_change
from secrets_portal.config.history import build_history

MARKED = "MARKED-fake-value"
ROUTES = [
    (build_history, "GET /api/session"),
    (build_history, "GET /api/history"),
    (closed_change, "GET /api/secrets"),
    (closed_change, "GET /api/secret"),
    (closed_change, "POST /api/changes"),
]


@pytest.mark.parametrize(
    ("user", "access", "accounts"),
    [
        ("sec", "secops", ["develop", "production"]),
        ("aud", "auditor", ["develop", "production"]),
        ("dev", "none", []),
    ],
)
def test_session(directory: Directory, user: str, access: str, accounts: list[str]) -> None:
    response = build_history(environment(), directory)(event("GET /api/session", f"IdentityCenter_{user}"))
    assert response["statusCode"] == 200
    assert response["headers"]["cache-control"] == "no-store"
    answer = body(response)
    assert (answer["user_name"], answer["access"], answer["mode"]) == (user, access, "accounts")
    assert [account["slug"] for account in answer["accounts"]] == accounts


@pytest.mark.parametrize(
    ("changes", "expected"),
    [
        ({}, {"develop": "111111111111", "production": "222222222222"}),
        (
            {"MODE": "practice", "ACCOUNT_SLUGS": "practice", "PRACTICE_ACCOUNT_ID": "123456789012"},
            {"practice": "123456789012"},
        ),
    ],
)
def test_session_gives_the_id_of_each_account_only_with_access(
    directory: Directory, changes: dict[str, str], expected: dict[str, str], capsys: pytest.CaptureFixture[str]
) -> None:
    app = build_history(environment(**changes), directory)
    listed = body(app(event("GET /api/session", "IdentityCenter_aud")))["accounts"]
    assert {account["slug"]: account["account_id"] for account in listed} == expected
    refused = app(event("GET /api/session", "IdentityCenter_dev"))["body"]
    logged = capsys.readouterr().out
    assert not any(account_id in refused + logged for account_id in expected.values())


@pytest.mark.parametrize(
    ("changes", "variable"),
    [
        ({"DEVELOP_ACCOUNT_ID": ""}, "DEVELOP_ACCOUNT_ID"),
        ({"PRODUCTION_ACCOUNT_ID": "12345678901x"}, "PRODUCTION_ACCOUNT_ID"),
        ({"PRODUCTION_ACCOUNT_ID": "111111111111"}, "PRODUCTION_ACCOUNT_ID"),
        ({"MODE": "practice", "ACCOUNT_SLUGS": "practice"}, "PRACTICE_ACCOUNT_ID"),
        (
            {"MODE": "practice", "ACCOUNT_SLUGS": "practice", "PRACTICE_ACCOUNT_ID": "1234567890123"},
            "PRACTICE_ACCOUNT_ID",
        ),
    ],
)
def test_history_closes_on_a_wrong_account_id(
    directory: Directory, changes: dict[str, str], variable: str, capsys: pytest.CaptureFixture[str]
) -> None:
    response = build_history(environment(**changes), directory)(event("GET /api/session"))
    logged = capsys.readouterr().out
    assert (response["statusCode"], directory.lookups) == (500, 0)
    assert variable in logged
    assert not any(value and value in logged for name, value in changes.items() if name.endswith("_ID"))


def test_session_of_a_closed_portal_and_unknown_fields(directory: Directory) -> None:
    app = build_history(environment(MODE="none", ACCOUNT_SLUGS=""), directory)
    assert body(app(event("GET /api/session")))["accounts"] == []
    response = app(event("GET /api/session", query={"x": "1"}))
    assert (response["statusCode"], body(response)["error"]["code"]) == (400, "bad_request")


@pytest.mark.parametrize(
    ("build", "route", "user", "status", "code"),
    [
        (build_history, "GET /api/history", "dev", 403, "no_access"),
        (closed_change, "GET /api/secret", "aud", 403, "no_access"),
        (closed_change, "POST /api/changes", "aud", 403, "no_access"),
        (closed_change, "GET /api/other", "sec", 400, "bad_request"),
    ],
)
def test_other_routes_refuse(directory: Directory, build: Any, route: str, user: str, status: int, code: str) -> None:
    response = build(environment(), directory)(event(route, f"IdentityCenter_{user}"))
    assert (response["statusCode"], body(response)) == (status, {"error": {"code": code, "reference": "req-1"}})


@pytest.mark.parametrize(("build", "route"), ROUTES)
def test_a_silent_directory_denies_every_route(directory: Directory, build: Any, route: str) -> None:
    directory.down = True
    response = build(environment(), directory)(event(route))
    assert (response["statusCode"], body(response)["error"]["code"]) == (503, "access_not_verified")


def test_only_the_change_asks_the_directory_each_time(directory: Directory) -> None:
    app = closed_change(environment(), directory)
    for route in ("GET /api/secrets", "GET /api/secrets", "POST /api/changes", "POST /api/changes"):
        app(event(route))
    assert directory.lookups == 3


@pytest.mark.parametrize(
    ("request_event", "status"),
    [
        (event("GET /api/session", use="access"), 401),
        ({"routeKey": "GET /api/session"}, 401),
        (event("GET /api/session", "sec"), 403),
        (event("GET /api/session", None), 403),
    ],
)
def test_token_that_proves_no_user(directory: Directory, request_event: dict[str, Any], status: int) -> None:
    assert build_history(environment(), directory)(request_event)["statusCode"] == status
    assert directory.lookups == 0


def test_the_access_line_has_no_name(directory: Directory, capsys: pytest.CaptureFixture[str]) -> None:
    build_history(environment(), directory)(event("GET /api/session"))
    line = json.loads(capsys.readouterr().out)
    assert {name: value for name, value in line.items() if name != "time"} == {
        "level": "INFO",
        "event": "access",
        "route": "GET /api/session",
        "result": "ok",
        "reference": "req-1",
        "sub": "sub-1",
    }


@pytest.mark.parametrize(
    ("use", "subject", "logged"),
    [
        ("access", "sub-1", {"sub": "sub-1", "reason": "not_id_token"}),
        ("access", "a\nb\x1b" + "c" * 600, {"sub": "a b " + "c" * 508, "reason": "not_id_token"}),
        ("access", "", {}),
        ("access", 7, {}),
    ],
)
def test_the_access_line_names_the_subject_of_another_token(
    directory: Directory, capsys: pytest.CaptureFixture[str], use: str, subject: Any, logged: dict[str, str]
) -> None:
    response = build_history(environment(), directory)(event("GET /api/session", use=use, subject=subject))
    assert response == {"statusCode": 401, "headers": {"cache-control": "no-store"}}
    line = json.loads(capsys.readouterr().out)
    expected = {"level": "INFO", "event": "access", "route": "GET /api/session", "result": "401", "reference": "req-1"}
    assert {name: value for name, value in line.items() if name != "time"} == expected | logged
    assert directory.lookups == 0


def test_a_token_without_its_use_is_refused_and_its_subject_logged(
    directory: Directory, capsys: pytest.CaptureFixture[str]
) -> None:
    request_event = event("GET /api/session")
    del request_event["requestContext"]["authorizer"]["jwt"]["claims"]["token_use"]
    assert build_history(environment(), directory)(request_event)["statusCode"] == 401
    line = json.loads(capsys.readouterr().out)
    assert (line["sub"], line["reason"], directory.lookups) == ("sub-1", "not_id_token", 0)


def test_an_sdk_error_is_logged_without_its_text(capsys: pytest.CaptureFixture[str]) -> None:
    class Broken(Directory):
        def find_user(self, user_name: str, group_ids: Any) -> Any:
            raise ValueError(f"Parameter validation failed: {MARKED}")

    response = closed_change(environment(), Broken())(event("POST /api/changes"))
    logged = capsys.readouterr().out
    assert (response["statusCode"], body(response)["error"]["code"]) == (500, "internal_error")
    assert MARKED not in response["body"] + logged
    assert '"error": "ValueError"' in logged
    assert logging.getLogger("botocore").level == logging.WARNING


@pytest.mark.parametrize(
    "changes",
    [
        {"IDENTITY_STORE_ID": ""},
        {"GROUP_IDS": '{"SecOps":"a","Auditor":"a"}'},
        {"GROUP_IDS": "not json"},
        {"MODE": "practice"},
        {"ACCOUNT_SLUGS": "develop,sandbox"},
        {"PRODUCTION_ACCOUNT_ID": ""},
        {"PRODUCTION_ACCOUNT_ID": "111111111111"},
        {"RECORDS_TABLE": ""},
        {"RENEWALS_TABLE": ""},
        {"KEY_ID": ""},
        {"ATTEMPTS_TOPIC_ARN": "not-an-arn"},
    ],
)
def test_wrong_configuration_closes_the_function(
    directory: Directory, changes: dict[str, str], capsys: pytest.CaptureFixture[str]
) -> None:
    response = build_change(environment(**changes), directory)(event("GET /api/secrets"))
    assert (response["statusCode"], directory.lookups) == (500, 0)
    assert "configuration_error" in capsys.readouterr().out


@pytest.mark.parametrize("name", ["change", "history"])
def test_handler(name: str, monkeypatch: pytest.MonkeyPatch) -> None:
    for key, value in (environment() | {"AWS_DEFAULT_REGION": "us-east-2"}).items():
        monkeypatch.setenv(key, value)
    handler = importlib.import_module(f"services.{name}.handler")
    assert handler.lambda_handler({}, None)["statusCode"] == 401

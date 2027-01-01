"""The two reading routes: only enabled secrets, never a value, never an empty list for a silent account."""

from typing import Any

import pytest
from aws_fakes import ACCOUNT, TAGS, client_error
from conftest import Directory, body
from test_change import SECRET, World, silent

from secrets_portal.adapters.outbound.secrets_manager import LIST_LIMIT


def item(name: str, **values: Any) -> dict[str, Any]:
    arn = f"arn:aws:secretsmanager:us-east-2:{ACCOUNT}:secret:{name}-AbCdEf"
    return {"ARN": arn, "Name": name, "Tags": TAGS} | values


def test_list_has_only_the_exact_tag_and_says_why_not(directory: Directory) -> None:
    world = World(directory)
    world.secrets.listed = [
        item("demo/b", OwningService="rds"),
        item("demo/a", Description="Demo"),
        # The filter of AWS is by prefix.
        item("demo/c", Tags=[{"Key": "secrets-portal", "Value": "enabled-not"}]),
        item("demo/d", DeletedDate="2026-12-01"),
    ]
    answer = body(world.get("GET /api/secrets", {"account": "develop"}))
    assert answer["complete"] is True
    assert [(found["secret"], found["changeable"], found["why_not"]) for found in answer["secrets"]] == [
        ("demo/a-AbCdEf", True, None),
        ("demo/b-AbCdEf", False, "managed"),
    ]
    session = world.secrets.roles[0]
    assert session["SourceIdentity"] == "user-sec"
    assert session["RoleSessionName"].startswith("sp-read-")
    assert "GetSecretValue" not in session["Policy"]


def test_a_long_list_says_that_it_is_partial(directory: Directory) -> None:
    world = World(directory)
    world.secrets.listed = [item(f"demo/{number}") for number in range(LIST_LIMIT + 5)]
    answer = body(world.get("GET /api/secrets", {"account": "develop"}))
    assert (answer["complete"], len(answer["secrets"])) == (False, LIST_LIMIT)


@pytest.mark.parametrize(
    ("account", "operation"), [("production", None), ("sandbox", None), ("develop", "assume_role"), ("develop", "list")]
)
def test_a_silent_account_is_never_an_empty_list(directory: Directory, account: str, operation: str | None) -> None:
    world = World(directory)
    if operation:
        world.secrets.fail[operation] = [silent()]
    response = world.get("GET /api/secrets", {"account": account})
    assert (response["statusCode"], body(response)["error"]["code"]) == (503, "account_not_available")


def test_form_of_a_secret(directory: Directory) -> None:
    world = World(directory)
    answer = body(world.get("GET /api/secret", {"account": "develop", "secret": SECRET}))
    assert (answer["secret"], answer["expected_version"], answer["key_id"]) == (SECRET, "v1", "key-1")
    assert (answer["changeable"], answer["public_key"]) == (True, "c3BraQ==")
    assert "get" not in world.secrets.calls


@pytest.mark.parametrize(
    ("query", "setup", "status", "code"),
    [
        ({"account": "sandbox", "secret": SECRET}, None, 404, "secret_not_available"),
        ({"account": "develop", "secret": "demo/*"}, None, 404, "secret_not_available"),
        ({"account": "develop", "secret": SECRET}, "untagged", 404, "secret_not_available"),
        ({"account": "develop", "secret": SECRET}, "ResourceNotFoundException", 404, "secret_not_available"),
        ({"account": "develop", "secret": SECRET}, "InternalServiceError", 503, "account_not_available"),
        ({"account": "production", "secret": SECRET}, None, 503, "account_not_available"),
        ({"account": "develop"}, None, 400, "bad_request"),
        ({"account": "develop", "secret": SECRET, "x": "1"}, None, 400, "bad_request"),
    ],
)
def test_form_refusals(directory: Directory, query: dict[str, str], setup: str | None, status: int, code: str) -> None:
    world = World(directory)
    if setup == "untagged":
        world.secrets.metadata["Tags"] = []
    elif setup:
        world.secrets.fail["describe"] = [client_error(setup)]
    response = world.get("GET /api/secret", query)
    assert (response["statusCode"], body(response)["error"]["code"]) == (status, code)
    assert not world.topic.sent
    assert not world.records()

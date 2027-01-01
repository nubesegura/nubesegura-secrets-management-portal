"""The rules of a change: the cases shared with the site and the signals of a secret."""

import json
import re
import traceback
from pathlib import Path
from typing import Any

import pytest

from secrets_portal.domain.causes import Rejected
from secrets_portal.domain.context import parse_context, require_user
from secrets_portal.domain.secrets import is_enabled, why_not
from secrets_portal.domain.values import change_one_key, check_new_value

CASES = json.loads((Path(__file__).parents[1] / "cases" / "changes.json").read_text(encoding="utf-8"))
MARKED = "MARKED-fake-value"


def cases(group: str) -> list[Any]:
    return [pytest.param(case, id=case["name"]) for case in CASES[group]]


def text(value: str | dict[str, Any]) -> str:
    if isinstance(value, str):
        return value
    return str(value["prefix"] + value["repeat"] * value["count"] + value["suffix"])


def outside_strings(document: str) -> str:
    return "".join(re.findall(r'"(?:\\.|[^"\\])*"|[^"\s]+', document))


def code_of(action: Any) -> str | None:
    try:
        action()
    except Rejected as rejection:
        return str(rejection.cause)
    return None


@pytest.mark.parametrize("case", cases("contexts"))
def test_context(case: dict[str, Any]) -> None:
    def read() -> None:
        context = parse_context(case["context"])
        require_user(context, case.get("sub", context.user))

    assert code_of(read) == case["code"]


@pytest.mark.parametrize(
    ("way", "case"),
    [pytest.param("json", case, id=case["name"]) for case in CASES["whole_json"]]
    + [pytest.param("text", case, id=f"text, {case['name']}") for case in CASES["plain_text"]],
)
def test_new_value(way: str, case: dict[str, Any]) -> None:
    assert code_of(lambda: check_new_value(way, text(case["value"]))) == case["code"]


@pytest.mark.parametrize("case", cases("one_key"))
def test_one_key(case: dict[str, Any]) -> None:
    def change() -> str:
        return change_one_key(text(case["current"]), case["key_name"], text(case["value"]))

    assert code_of(change) == case["code"]
    if case["code"] is None:
        assert outside_strings(change()) == case["result"]


@pytest.mark.parametrize(
    "action",
    [
        lambda: check_new_value("json", f'{{"a":"{MARKED}"'),
        lambda: change_one_key(MARKED, "a", "b"),
        lambda: change_one_key(f'{{"a":{{"{MARKED}":1}}}}', "a", "b"),
        lambda: parse_context(f"{{{MARKED}"),
    ],
)
def test_no_error_text_has_content(action: Any) -> None:
    with pytest.raises(Rejected) as rejection:
        action()
    assert rejection.value.__context__ is None
    assert MARKED not in "".join(traceback.format_exception(rejection.value))


@pytest.mark.parametrize("document", ["[" * 100_000, '{"v":' + "9" * 10_000 + "}", '{"v":"\\ud800"}'])
def test_hostile_text_is_rejected_not_raised(document: str) -> None:
    assert code_of(lambda: parse_context(document)) == "bad_request"


def test_an_escaped_surrogate_stays_as_written() -> None:
    assert change_one_key('{"a":"x","b":"\\ud800"}', "a", "y") == '{"a":"y","b":"\\ud800"}'


def test_only_the_exact_tag_enables() -> None:
    assert is_enabled({"secrets-portal": "enabled"})
    for tags in ({}, {"secrets-portal": "enabled-x"}, {"secrets-portal-x": "enabled"}, {"Secrets-Portal": "enabled"}):
        assert not is_enabled(tags)


@pytest.mark.parametrize(
    ("signals", "reason"),
    [
        ({}, None),
        ({"rotation_enabled": True, "owning_service": "rds"}, "rotates"),
        ({"owning_service": "rds"}, "managed"),
        ({"primary_region": "us-west-2"}, "replica"),
        ({"primary_region": "us-east-2"}, None),
    ],
)
def test_why_a_secret_is_not_changeable(signals: dict[str, Any], reason: str | None) -> None:
    assert why_not(region="us-east-2", **signals) == reason

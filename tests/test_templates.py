"""Rules of the templates that no linter knows. They read the real templates."""

from pathlib import Path
from typing import Any

from cfnlint.decode import decode  # type: ignore[import-untyped]

TEMPLATES = Path(__file__).parents[1] / "templates"
SWITCHES = {"LoginEnabled", "Targets"}
CHANGE_ARN = "arn:${AWS::Partition}:iam::${AWS::AccountId}:role/iamr-useast2-secretsportal-change-org"


def load(name: str = "app") -> Any:
    template, errors = decode(str(TEMPLATES / f"{name}.yaml"))
    assert not errors and template is not None
    return template


def of_type(template: Any, kind: str) -> dict[str, Any]:
    return {name: item["Properties"] for name, item in template["Resources"].items() if item["Type"] == kind}


def refs(node: Any) -> set[str]:
    if isinstance(node, dict):
        own = {node["Ref"]} if "Ref" in node else set()
        return own.union(*(refs(item) for item in node.values()))
    if isinstance(node, list):
        return set().union(*(refs(item) for item in node))
    return set()


def value_of(node: Any, template: Any, values: dict[str, str]) -> Any:
    """The part of the condition language that the templates use."""
    if not isinstance(node, dict):
        return node
    ((function, argument),) = node.items()
    if function == "Ref":
        return values[argument]
    items = [value_of(item, template, values) for item in argument]
    if function == "Fn::Equals":
        return items[0] == items[1]
    assert function == "Fn::Or", function
    return any(items)


def resolved(node: Any, holds: dict[str, bool]) -> Any:
    """The node as CloudFormation builds it: `Fn::If` resolved, `AWS::NoValue` removed."""
    if isinstance(node, dict):
        if "Fn::If" in node:
            condition, yes, no = node["Fn::If"]
            return resolved(yes if holds[condition] else no, holds)
        return {key: value for key, item in node.items() if (value := resolved(item, holds)) != {"Ref": "AWS::NoValue"}}
    if isinstance(node, list):
        return [value for item in node if (value := resolved(item, holds)) != {"Ref": "AWS::NoValue"}]
    return node


def statements(role: Any) -> list[dict[str, Any]]:
    assert "ManagedPolicyArns" not in role
    return [statement for policy in role["Policies"] for statement in policy["PolicyDocument"]["Statement"]]


def actions(statement: dict[str, Any]) -> list[str]:
    found = statement["Action"]
    return [found] if isinstance(found, str) else list(found)


def test_conditions_read_only_the_switches() -> None:
    assert refs(load().get("Conditions", {})) <= SWITCHES


def test_without_targets_the_change_function_reaches_no_account() -> None:
    template = load()
    holds = {name: value_of(node, template, {"Targets": "none"}) for name, node in template["Conditions"].items()}
    role = resolved(template["Resources"]["ChangeRole"]["Properties"], holds)
    function = resolved(template["Resources"]["ChangeFunction"]["Properties"], holds)

    assert not [a for s in statements(role) for a in actions(s) if a.startswith("sts:")]
    assert not refs([role, function]) & {"DevelopAccountId", "ProductionAccountId"}


def test_without_login_there_is_no_provider_and_no_client() -> None:
    template = load()

    assert not of_type(template, "AWS::Cognito::UserPoolIdentityProvider")
    assert not of_type(template, "AWS::Cognito::UserPoolClient")
    assert of_type(template, "AWS::ApiGatewayV2::Authorizer")["Authorizer"]["JwtConfiguration"]["Audience"] == [
        "no-login-client"
    ]
    assert all(route["AuthorizationType"] == "JWT" for route in of_type(template, "AWS::ApiGatewayV2::Route").values())


def test_only_the_change_role_decrypts_with_the_portal_key() -> None:
    template = load()
    policy = template["Resources"]["PortalKey"]["Properties"]["KeyPolicy"]["Statement"]
    role_arn = {"Fn::GetAtt": ["ChangeRole", "Arn"]}

    decrypting = [s for s in policy if s["Effect"] == "Allow" and {"kms:Decrypt", "kms:*"} & set(actions(s))]
    assert [s["Principal"] for s in decrypting] == [{"AWS": role_arn}]
    deny = next(s for s in policy if s["Effect"] == "Deny")
    assert deny["Principal"] == "*" and "kms:Decrypt" in actions(deny)
    assert deny["Condition"] == {"ArnNotEquals": {"aws:PrincipalArn": {"Fn::Sub": CHANGE_ARN}}}
    # No identity policy decrypts anything but the key of the Identity Center instance.
    for role in of_type(template, "AWS::IAM::Role").values():
        for statement in statements(role):
            if [a for a in actions(statement) if a.startswith("kms:")]:
                assert statement["Resource"] == {"Ref": "InstanceKeyArn"}


def test_the_records_are_protected_expire_and_can_be_recovered() -> None:
    table = load()["Resources"]["RecordsTable"]
    properties = table["Properties"]
    policy = properties["ResourcePolicy"]["PolicyDocument"]["Statement"]
    found = {
        s["Sid"]: (
            s["Effect"],
            s["Principal"],
            {a.removeprefix("dynamodb:") for a in actions(s)},
            [r["Fn::Sub"].split(":table/")[1] for r in s["Resource"]],
            {
                k: [v["Fn::Sub"].split("::${AWS::AccountId}:")[1] for v in c["aws:PrincipalArn"]]
                for k, c in s.get("Condition", {}).items()
            },
        )
        for s in policy
    }

    assert table["DeletionPolicy"] == "RetainExceptOnCreate" and properties["DeletionProtectionEnabled"] is True
    assert properties["TimeToLiveSpecification"] == {"AttributeName": "expires_at", "Enabled": True}
    assert properties["PointInTimeRecoverySpecification"]["RecoveryPeriodInDays"] == 7
    # Design 8.3: every statement denies all but the named roles, on the table and its index.
    change, history = (f"role/iamr-useast2-secretsportal-{name}-org" for name in ("change", "history"))
    admins = ["role/iamr-useast2-baseline-breakglass-org", "root"]
    on = ["tb-useast2-secretsportal-records-org", "tb-useast2-secretsportal-records-org/index/*"]

    def deny(names: str, *allowed: str) -> tuple[Any, ...]:
        return "Deny", "*", set(names.split()), on, {"ArnNotEquals": list(allowed)} if allowed else {}

    assert len(found) == len(policy)
    assert found == {
        "DenyReadOfOneRecord": deny("GetItem", change, *admins),
        "DenyQuery": deny("Query", history, *admins),
        "DenyOtherReads": deny("BatchGetItem Scan ConditionCheckItem PartiQLSelect", *admins),
        "DenyWriteOfARecord": deny("PutItem UpdateItem", change),
        "DenyOtherWrites": deny("DeleteItem BatchWriteItem PartiQLInsert PartiQLUpdate PartiQLDelete"),
        "DenyCopiesAndDeletion": deny(
            "CreateBackup ExportTableToPointInTime RestoreTableToPointInTime EnableKinesisStreamingDestination"
            " DeleteTable"
        ),
    }


def test_the_outputs_are_only_the_public_ones() -> None:
    assert set(load()["Outputs"]) == {"DistributionId", "SiteAddress", "LoginDomain", "Mode"}


def test_the_access_log_of_the_distribution_has_no_query() -> None:
    fields = load("edge")["Resources"]["AccessLogDelivery"]["Properties"]["RecordFields"]

    assert "cs-uri-stem" in fields and not {"cs-uri-query", "cs(Referer)", "cs(Cookie)"} & set(fields)

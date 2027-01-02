"""Rules of the templates that no linter knows. They read the real templates."""

from pathlib import Path
from typing import Any

import pytest
from cfnlint.decode import decode  # type: ignore[import-untyped]

TEMPLATES = Path(__file__).parents[1] / "templates"
SWITCHES = {"LoginEnabled", "Targets", "AddressStage"}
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
    if function == "Condition":
        return value_of(template["Conditions"][argument], template, values)
    items = [value_of(item, template, values) for item in argument]
    if function == "Fn::Equals":
        return items[0] == items[1]
    if function == "Fn::Not":
        return not items[0]
    if function == "Fn::And":
        return all(items)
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


def built(login: str = "false", targets: str = "none", stage: str = "none") -> Any:
    """The application template as CloudFormation builds it with these switches."""
    template = load()
    # The edge stack gives the certificate before both and own.
    certificate = "certificate" if stage in ("both", "own") else ""
    values = {"LoginEnabled": login, "Targets": targets, "AddressStage": stage, "SiteCertificateArn": certificate}
    holds = {name: value_of(node, template, values) for name, node in template["Conditions"].items()}
    return {
        section: {
            name: resolved(item, holds)
            for name, item in template[section].items()
            if "Condition" not in item or holds[item["Condition"]]
        }
        for section in ("Resources", "Outputs")
    }


def statements(role: Any) -> list[dict[str, Any]]:
    assert "ManagedPolicyArns" not in role
    return [statement for policy in role["Policies"] for statement in policy["PolicyDocument"]["Statement"]]


def actions(statement: dict[str, Any]) -> list[str]:
    found = statement["Action"]
    return [found] if isinstance(found, str) else list(found)


def test_conditions_read_only_the_switches() -> None:
    # The certificate is not a switch: it only guards the distribution against an empty value.
    assert refs(load().get("Conditions", {})) <= SWITCHES | {"SiteCertificateArn"}


def test_develop_and_production_must_be_different_accounts() -> None:
    template = load()
    rule = template["Rules"]["ProductionValues"]

    def passes(develop: str, production: str) -> bool:
        values = {"DevelopAccountId": develop, "ProductionAccountId": production}
        return all(value_of(item["Assert"], template, values) for item in rule["Assertions"])

    assert rule["RuleCondition"] == {"Fn::Equals": [{"Ref": "Targets"}, "develop-and-production"]}
    assert passes("111111111111", "222222222222") and not passes("111111111111", "111111111111")


def test_without_targets_the_change_function_reaches_no_account() -> None:
    resources = built()["Resources"]
    role = resources["ChangeRole"]["Properties"]
    function = resources["ChangeFunction"]["Properties"]

    assert not [a for s in statements(role) for a in actions(s) if a.startswith("sts:")]
    assert not refs([role, function]) & {"DevelopAccountId", "ProductionAccountId"}


def test_without_login_there_is_no_provider_and_no_client() -> None:
    template = built()

    assert not of_type(template, "AWS::Cognito::UserPoolIdentityProvider")
    assert not of_type(template, "AWS::Cognito::UserPoolClient")
    assert of_type(template, "AWS::ApiGatewayV2::Authorizer")["Authorizer"]["JwtConfiguration"]["Audience"] == [
        "no-login-client"
    ]
    assert all(route["AuthorizationType"] == "JWT" for route in of_type(template, "AWS::ApiGatewayV2::Route").values())


def test_with_login_one_provider_and_a_client_without_password_flow() -> None:
    template = built(login="true")
    client = of_type(template, "AWS::Cognito::UserPoolClient")["UserPoolClient"]

    assert list(of_type(template, "AWS::Cognito::UserPoolIdentityProvider")) == ["IdentityProvider"]
    assert client["ExplicitAuthFlows"] == ["ALLOW_REFRESH_TOKEN_AUTH"] and client["AllowedOAuthFlows"] == ["code"]
    assert (client["IdTokenValidity"], client["RefreshTokenValidity"]) == (5, 60)
    assert client["TokenValidityUnits"]["IdToken"] == client["TokenValidityUnits"]["RefreshToken"] == "minutes"
    authorizer = of_type(template, "AWS::ApiGatewayV2::Authorizer")["Authorizer"]
    assert authorizer["JwtConfiguration"]["Audience"] == [{"Ref": "UserPoolClient"}]
    assert "ClientId" in template["Outputs"]


def test_each_function_admits_only_the_routes_of_its_api() -> None:
    template = built()
    routes = of_type(template, "AWS::ApiGatewayV2::Route").values()
    for name in ("Change", "History"):
        policy = template["Resources"][f"{name}ResourcePolicy"]["Properties"]["PolicyDocument"]["Statement"]
        allow, deny = sorted(policy, key=lambda s: s["Effect"])
        admitted = allow["Condition"]["ArnLike"]["aws:SourceArn"]
        own = [r["RouteKey"] for r in routes if r["Target"]["Fn::Sub"] == f"integrations/${{{name}Integration}}"]

        assert sorted(arn["Fn::Sub"].split("/*/")[1] for arn in admitted) == sorted(k.replace(" ", "") for k in own)
        assert deny["Action"] == ["lambda:InvokeFunction", "lambda:InvokeFunctionUrl"]
        assert deny["Principal"] == "*" and deny["Condition"] == {"ArnNotLike": {"aws:SourceArn": admitted}}


@pytest.mark.parametrize("targets", ["none", "develop", "develop-and-production"])
def test_nothing_of_practice_exists_with_another_value(targets: str) -> None:
    template = built(targets=targets)

    assert not of_type(template, "AWS::SecretsManager::Secret")
    assert "PracticeRole" not in template["Resources"]
    assert "practice-org" not in str(template["Resources"]["ChangeRole"])


@pytest.mark.parametrize(
    ("targets", "connected"),
    [("none", []), ("develop", ["Develop"]), ("develop-and-production", ["Develop", "Production"])],
)
def test_each_value_gives_exactly_its_accounts(targets: str, connected: list[str]) -> None:
    resources = built(targets=targets)["Resources"]
    entry = statements(resources["ChangeRole"]["Properties"])
    found = [(actions(s), s["Resource"]["Fn::Sub"]) for s in entry if "sts:AssumeRole" in actions(s)]

    assert found == [
        (
            ["sts:AssumeRole", "sts:SetSourceIdentity"],
            CHANGE_ARN.replace("AWS::AccountId", f"{name}AccountId").replace(
                "secretsportal-change", "accounts-secretswriter"
            ),
        )
        for name in connected
    ]
    for name in ("ChangeRole", "ChangeFunction", "HistoryFunction"):
        used = refs(resources[name]) & {"DevelopAccountId", "ProductionAccountId"}
        assert used <= {f"{account}AccountId" for account in connected}
    variables = resources["ChangeFunction"]["Properties"]["Environment"]["Variables"]
    assert {k for k in variables if k.endswith("_ACCOUNT_ID")} == {f"{a.upper()}_ACCOUNT_ID" for a in connected}


@pytest.mark.parametrize(
    ("targets", "accounts"),
    [
        ("none", {}),
        ("practice", {"PRACTICE": "AWS::AccountId"}),
        ("develop", {"DEVELOP": "DevelopAccountId"}),
        ("develop-and-production", {"DEVELOP": "DevelopAccountId", "PRODUCTION": "ProductionAccountId"}),
    ],
)
def test_the_history_function_is_told_the_id_of_each_connected_account(targets: str, accounts: dict[str, str]) -> None:
    resources = built(targets=targets)["Resources"]
    variables = resources["HistoryFunction"]["Properties"]["Environment"]["Variables"]

    assert {k: v for k, v in variables.items() if k.endswith("_ACCOUNT_ID")} == {
        f"{name}_ACCOUNT_ID": {"Ref": ref} for name, ref in accounts.items()
    }


def test_the_practice_role_trusts_the_change_role_in_two_statements() -> None:
    template = built(targets="practice")
    trust = template["Resources"]["PracticeRole"]["Properties"]["AssumeRolePolicyDocument"]["Statement"]
    found = {s["Action"]: (s["Principal"], sorted(s["Condition"]["StringLike"])) for s in trust}
    principal = {"AWS": {"Fn::Sub": CHANGE_ARN}}

    assert found == {
        "sts:AssumeRole": (principal, ["sts:RoleSessionName", "sts:SourceIdentity"]),
        "sts:SetSourceIdentity": (principal, ["sts:SourceIdentity"]),
    }
    # A plain string: IAM resolves the variable, CloudFormation must not.
    assert [s["Condition"]["StringEquals"] for s in trust] == [{"aws:PrincipalOrgID": "${aws:ResourceOrgID}"}] * 2
    entry = statements(template["Resources"]["ChangeRole"]["Properties"])
    assert [s["Resource"] for s in entry if "sts:AssumeRole" in actions(s)] == [
        {"Fn::Sub": CHANGE_ARN.replace("-change-org", "-practice-org")}
    ]
    # Secrets Manager generates every value: none is written in the template.
    secrets = of_type(template, "AWS::SecretsManager::Secret").values()
    assert len(secrets) == 2 and not [s for s in secrets if "SecretString" in s or "GenerateSecretString" not in s]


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
    for role in of_type(built(), "AWS::IAM::Role").values():
        for statement in statements(role):
            if [a for a in actions(statement) if a.startswith("kms:")]:
                assert statement["Resource"] == {"Ref": "InstanceKeyArn"}
    # The practice role has a KMS permission too: only for tagged keys, through Secrets Manager.
    practice = of_type(built(targets="practice"), "AWS::IAM::Role")["PracticeRole"]
    through = [s["Condition"]["StringEquals"] for s in statements(practice) if "kms:Decrypt" in actions(s)]
    assert through == [
        {"aws:ResourceTag/secrets-portal": "enabled", "kms:ViaService": "secretsmanager.us-east-2.amazonaws.com"}
    ]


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
    managers = ["role/iamr-useast2-baseline-githubdeploy-org", *admins]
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
        "DenyTableAdministration": deny(
            "PutResourcePolicy DeleteResourcePolicy UpdateTable UpdateContinuousBackups UpdateTimeToLive", *managers
        ),
    }


def test_the_topic_of_attempts_takes_only_the_notices_of_the_change_role() -> None:
    policy = load()["Resources"]["AttemptsTopicPolicy"]["Properties"]["PolicyDocument"]["Statement"]
    found = {}
    for statement in policy:
        allowed = statement["Condition"].get("ArnNotEquals", {}).get("aws:PrincipalArn")
        if allowed:
            assert (statement["Effect"], statement["Principal"]) == ("Deny", "*")
            assert statement["Resource"] == {"Ref": "AttemptsTopic"}
            names = allowed if isinstance(allowed, list) else [allowed]
            found[" ".join(actions(statement))] = [v["Fn::Sub"].split("::${AWS::AccountId}:")[1] for v in names]

    assert found == {
        "sns:Publish": ["role/iamr-useast2-secretsportal-change-org"],
        "sns:Subscribe sns:SetTopicAttributes sns:AddPermission sns:RemovePermission sns:DeleteTopic"
        " sns:PutDataProtectionPolicy": [
            f"role/iamr-useast2-baseline-{name}-org" for name in ("githubdeploy", "breakglass")
        ]
        + ["root"],
    }


def test_the_outputs_are_only_the_public_ones() -> None:
    assert set(built()["Outputs"]) == {"DistributionId", "SiteAddress", "LoginDomain", "Mode"}


@pytest.mark.parametrize(
    ("stage", "sign_in", "own_origin", "closed"),
    [
        ("none", ["aws"], False, False),
        ("prepare", ["aws", "own"], False, False),
        ("both", ["aws", "own"], True, False),
        ("own", ["own"], True, True),
    ],
)
def test_each_address_stage(stage: str, sign_in: list[str], own_origin: bool, closed: bool) -> None:
    template = built(login="true", stage=stage)
    resources = template["Resources"]
    names = {"aws": "https://${Distribution.DomainName}/", "own": "https://${SiteDomainName}/"}
    client = resources["UserPoolClient"]["Properties"]
    distribution = resources["Distribution"]["Properties"]["DistributionConfig"]
    origin = distribution["Origins"][1]["DomainName"]

    assert [url["Fn::Sub"] for url in client["CallbackURLs"]] == [names[name] for name in sign_in]
    assert [url["Fn::Sub"] for url in client["LogoutURLs"]] == [names[name] + "?signed-out" for name in sign_in]
    assert (origin == {"Ref": "ApiDomain"}) is own_origin is ("Aliases" in distribution)
    assert resources["Api"]["Properties"]["DisableExecuteApiEndpoint"] is closed
    assert ("ApiDomain" in resources) is (stage != "none") is ("ApiRegionalDomainName" in template["Outputs"])


def test_the_access_log_of_the_distribution_has_no_query() -> None:
    fields = load("edge")["Resources"]["AccessLogDelivery"]["Properties"]["RecordFields"]

    assert "cs-uri-stem" in fields and not {"cs-uri-query", "cs(Referer)", "cs(Cookie)"} & set(fields)

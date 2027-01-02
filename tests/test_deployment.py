"""The deployment scheme: deploy prepares change sets, apply executes one plan. `aws`, `sam` and `gh` are fakes."""

import json
import os
import subprocess
from pathlib import Path
from typing import Any

import pytest
import yaml  # type: ignore[import-untyped]
from cfnlint.decode import decode  # type: ignore[import-untyped]

ROOT = Path(__file__).parents[1]
APP = "stk-useast2-secretsportal-app-org"
EDGE = "stk-useast1-secretsportal-edge-org"
SHA = "a" * 40
PLAN = f"plan-{SHA}-7-1"
LEAKS = ["123456789012", "210987654321", "arn:aws:", "owner@example.com", "bckt-private", "d-0123456789"]
PRIVATE = {
    "ALERT_EMAIL": "owner@example.com",
    "IDENTITY_STORE_ID": "d-0123456789",
    "INSTANCE_KEY_ARN": "arn:aws:kms:us-east-2:123456789012:key/abc",
    "GROUP_IDS": '{"SecOps":"g-one","Auditor":"g-two"}',
    "SAML_METADATA_URL": "https://example.com/metadata/x",
    "DEVELOP_ACCOUNT_ID": "210987654321",
    "PRODUCTION_ACCOUNT_ID": "123456789012",
}


def change(logical_id: str, action: str = "Add", replacement: str | None = None) -> dict[str, str]:
    item = {"LogicalResourceId": logical_id, "ResourceType": "AWS::S3::Bucket", "Action": action}
    return item if replacement is None else {**item, "Replacement": replacement}


def deployed() -> dict[str, Any]:
    return {name: {"status": "UPDATE_COMPLETE", "parameters": {"DistributionId": "E1OLD"}} for name in (APP, EDGE)}


class Pipeline:
    def __init__(self, tmp: Path, switches: dict[str, str] | None = None, **state: Any) -> None:
        self.tmp = tmp
        # A copy of what the script reads, so that the committed switches do not decide the tests.
        self.repo = tmp / "repo"
        for folder in ("scripts", "parameters", "src/backend"):
            (self.repo / folder).mkdir(parents=True)
        (self.repo / "src/backend/handler.py").write_text("# built\n")
        for name in ("scripts/changesets.sh", "samconfig.toml", "templates"):
            (self.repo / name).symlink_to(ROOT / name)
        values = json.loads((ROOT / "parameters/org.json").read_text())
        values |= {"LoginEnabled": "false", "Targets": "none", "AddressStage": "none"} | (switches or {})
        (self.repo / "parameters/org.json").write_text(json.dumps(values))
        (tmp / "bin").mkdir()
        for tool in ("aws", "sam", "gh"):
            (tmp / "bin" / tool).symlink_to(ROOT / "tests/fakes/tool.py")
        self.path = tmp / "state.json"
        start = {"stacks": {}, "sets": {}, "calls": [], "changes": {}, "distribution": "E1OLD", "head": SHA, "runs": []}
        self.path.write_text(json.dumps({**start, **state}))
        self.private = dict(PRIVATE)
        self.output = ""

    def state(self) -> dict[str, Any]:
        return json.loads(self.path.read_text())  # type: ignore[no-any-return]

    def update(self, **values: Any) -> None:
        self.path.write_text(json.dumps({**self.state(), **values}))

    def run(self, *arguments: str) -> subprocess.CompletedProcess[str]:
        env = {
            "PATH": f"{self.tmp / 'bin'}:{os.environ['PATH']}",
            "FAKE_STATE": str(self.path),
            "RUNNER_TEMP": str(self.tmp),
            "GITHUB_STEP_SUMMARY": str(self.tmp / "summary.md"),
            "GITHUB_OUTPUT": str(self.tmp / "output"),
            "GITHUB_REPOSITORY": "org/portal",
            "GITHUB_SHA": SHA,
            "GITHUB_RUN_NUMBER": "7",
            "GITHUB_RUN_ATTEMPT": "1",
            **self.private,
        }
        script = ["bash", str(self.repo / "scripts/changesets.sh"), *arguments]
        result = subprocess.run(script, env=env, capture_output=True, text=True, timeout=60)  # noqa: S603
        self.output = result.stdout + result.stderr
        return result

    def summary(self) -> str:
        path = self.tmp / "summary.md"
        return path.read_text() if path.exists() else ""

    def operations(self, operation: str) -> list[str]:
        """The stacks on which an operation of CloudFormation was called."""
        return [call[call.index("--stack-name") + 1] for call in self.state()["calls"] if operation in call]

    def assert_nothing_private(self) -> None:
        # A mask command is read by the runner and never shown.
        shown = [line for line in self.output.splitlines() if not line.startswith("::add-mask::")]
        text = "\n".join(shown) + self.summary()
        assert not [value for value in LEAKS if value in text], text


def workflow(name: str) -> Any:
    return yaml.safe_load((ROOT / f".github/workflows/{name}.yml").read_text(encoding="utf-8"))


def test_every_private_parameter_of_the_templates_is_passed_and_masked(tmp_path: Path) -> None:
    private: set[str] = set()
    for name in ("app", "edge"):
        template, _ = decode(str(ROOT / f"templates/{name}.yaml"))
        private |= {key for key, value in template["Parameters"].items() if value.get("NoEcho")}
    pipeline = Pipeline(tmp_path, changes={APP: [change("Api")]})

    assert pipeline.run("plan").returncode == 0, pipeline.output
    passed = {item["ParameterKey"] for item in pipeline.state()["sets"][f"{APP}/{PLAN}"]["parameters"]}
    # The certificate is not a secret of the environment: it comes from the edge stack.
    assert private - {"SiteCertificateArn"} <= passed

    # Every secret of the plan is given to the mask step, which hides what a tool could print in another form.
    steps = workflow("deploy")["jobs"]["plan"]["steps"]
    masked = next(step for step in steps if step.get("name") == "Mask private values")
    assert set(masked["env"]) == {*PRIVATE, "ROLE_ARN"}
    assert pipeline.run("mask", "INSTANCE_KEY_ARN", "GROUP_IDS").returncode == 0, pipeline.output
    hidden = [line.removeprefix("::add-mask::") for line in pipeline.output.splitlines()]
    assert {"123456789012", "abc", "g-one", "g-two", "210987654321"} <= set(hidden)


@pytest.mark.parametrize(
    ("switches", "missing"),
    [
        ({"LoginEnabled": "true"}, "SAML_METADATA_URL"),
        ({"Targets": "develop"}, "DEVELOP_ACCOUNT_ID"),
        ({"Targets": "develop-and-production"}, "PRODUCTION_ACCOUNT_ID"),
    ],
)
def test_a_switch_that_is_on_without_its_value_stops_the_plan(
    tmp_path: Path, switches: dict[str, str], missing: str
) -> None:
    # The stack already has a value: an emptied secret disconnects nothing and the plan still stops.
    pipeline = Pipeline(tmp_path, switches, stacks=deployed())
    pipeline.private[missing] = ""

    assert pipeline.run("plan").returncode != 0
    assert missing in pipeline.output and pipeline.state()["calls"] == []


def test_the_first_deployment_plans_the_application_and_apply_does_the_edge_stack_after_it(tmp_path: Path) -> None:
    pipeline = Pipeline(tmp_path, changes={APP: [change("Distribution")], EDGE: [change("AccessLogGroup")]})

    assert pipeline.run("plan").returncode == 0, pipeline.output
    assert pipeline.operations("create-change-set") == [APP]
    assert pipeline.operations("execute-change-set") == []
    assert "FIRST DEPLOYMENT" in pipeline.summary() and f"`{PLAN}`" in pipeline.summary()
    pipeline.assert_nothing_private()

    assert pipeline.run("apply", PLAN).returncode == 0, pipeline.output
    assert pipeline.operations("execute-change-set") == [APP, EDGE]
    assert pipeline.operations("update-termination-protection") == [APP, EDGE]
    assert "Email of the attempts: confirmed" in pipeline.summary()
    pipeline.assert_nothing_private()


def test_an_update_plan_flags_deletions_and_a_failed_execution_shows_only_kinds_of_error(tmp_path: Path) -> None:
    changes = {APP: [change("SiteBucket", "Remove"), change("UserPool", "Modify", "True")]}
    pipeline = Pipeline(tmp_path, stacks=deployed(), changes=changes, execution_fails=True)

    assert pipeline.run("plan").returncode == 0, pipeline.output
    assert "**DELETED**" in pipeline.summary() and "**REPLACED**" in pipeline.summary()
    assert pipeline.run("apply", PLAN).returncode != 0
    assert "ValidationError" in pipeline.output
    pipeline.assert_nothing_private()


@pytest.mark.parametrize("targets", ["none", "practice"])
def test_a_pending_email_stops_apply_only_when_an_account_is_connected(tmp_path: Path, targets: str) -> None:
    pipeline = Pipeline(
        tmp_path, {"Targets": targets}, stacks=deployed(), changes={APP: [change("Api")]}, pending_email=True
    )
    assert pipeline.run("plan").returncode == 0, pipeline.output

    assert (pipeline.run("apply", PLAN).returncode == 0) is (targets == "none"), pipeline.output
    assert pipeline.operations("execute-change-set") == ([APP] if targets == "none" else [])
    assert "Email of the attempts: pending" in pipeline.summary()
    pipeline.assert_nothing_private()


def test_a_new_email_subscription_is_not_applied_with_an_account_connected(tmp_path: Path) -> None:
    changes = {APP: [change("AttemptsSubscription", "Modify", "True")]}
    pipeline = Pipeline(tmp_path, {"Targets": "practice"}, stacks=deployed(), changes=changes)
    assert pipeline.run("plan").returncode == 0, pipeline.output

    assert pipeline.run("apply", PLAN).returncode != 0
    assert "Targets=none" in pipeline.output and pipeline.operations("execute-change-set") == []


@pytest.mark.parametrize(
    ("stage", "certificate", "accepted"), [("prepare", False, True), ("both", False, False), ("own", True, True)]
)
def test_both_and_own_are_planned_only_with_the_certificate_of_the_edge_stack(
    tmp_path: Path, stage: str, certificate: bool, accepted: bool
) -> None:
    stacks = deployed()
    stacks[EDGE]["certificate"] = certificate
    pipeline = Pipeline(tmp_path, {"AddressStage": stage}, stacks=stacks, changes={APP: [change("Api")]})

    assert (pipeline.run("plan").returncode == 0) is accepted, pipeline.output
    if certificate:
        passed = pipeline.state()["sets"][f"{APP}/{PLAN}"]["parameters"]
        assert "SiteCertificateArn" in {item["ParameterKey"] for item in passed}
    pipeline.assert_nothing_private()


@pytest.mark.parametrize("moment", ["upload", "after the plan"])
def test_code_that_is_not_the_build_is_never_executed(tmp_path: Path, moment: str) -> None:
    planted = moment == "upload"
    pipeline = Pipeline(tmp_path, stacks=deployed(), changes={APP: [change("Api")]}, code_replaced_at_upload=planted)

    assert (pipeline.run("plan").returncode == 0) is not planted, pipeline.output
    assert "--force-upload" in next(call for call in pipeline.state()["calls"] if call[0] == "sam")
    if planted:
        assert pipeline.operations("create-change-set") == []
    else:
        (tmp_path / "code.zip").write_bytes(b"replaced")
        assert pipeline.run("apply", PLAN).returncode != 0 and "changed after the plan" in pipeline.output
        assert pipeline.operations("execute-change-set") == []
    pipeline.assert_nothing_private()


@pytest.mark.parametrize(
    ("suffix", "accepted"), [("", True), ("\n\n", True), ("\n  Planted: {}\n", False)], ids=["none", "two", "other"]
)
def test_the_change_set_holds_the_packaged_template(tmp_path: Path, suffix: str, accepted: bool) -> None:
    pipeline = Pipeline(tmp_path, changes={APP: [change("Api")]}, template_suffix=suffix)

    assert (pipeline.run("plan").returncode == 0) is accepted, pipeline.output
    assert (tmp_path / "plan/plan.json").exists() is accepted
    assert pipeline.operations("get-template") == [APP]
    pipeline.assert_nothing_private()


def test_config_json_of_a_closed_portal_has_three_fields_and_an_empty_client(tmp_path: Path) -> None:
    pipeline = Pipeline(tmp_path)
    values = {"LoginDomain": "demo.example", "Mode": "none"}
    outputs = [{"OutputKey": key, "OutputValue": value} for key, value in values.items()]
    (tmp_path / "outputs.json").write_text(json.dumps(outputs))

    result = pipeline.run("site_config", str(tmp_path / "outputs.json"))

    assert result.returncode == 0, pipeline.output
    assert json.loads(result.stdout) == {"login_domain": "demo.example", "client_id": "", "mode": "none"}

    (tmp_path / "outputs.json").write_text(json.dumps([*outputs, {"OutputKey": "ClientId", "OutputValue": "demo"}]))
    assert json.loads(pipeline.run("site_config", str(tmp_path / "outputs.json")).stdout)["client_id"] == "demo"


def test_apply_takes_only_a_successful_run_of_the_head_of_main(tmp_path: Path) -> None:
    repository = {"full_name": "org/portal"}
    run = {"id": 99, "run_number": 7, "run_attempt": 1, "head_sha": SHA, "head_branch": "main", "event": "push"}
    run |= {"status": "completed", "conclusion": "success", "repository": repository, "head_repository": repository}
    pipeline = Pipeline(tmp_path, runs=[run])

    assert pipeline.run("check_run", PLAN).returncode == 0, pipeline.output
    pipeline.update(head="b" * 40)
    assert pipeline.run("check_run", PLAN).returncode != 0


def test_the_workflows_keep_the_split() -> None:
    deploy, apply = workflow("deploy"), workflow("apply")

    # YAML reads the key "on" as true. Only a person starts apply, and only on main, from the environment.
    assert list(apply[True]) == ["workflow_dispatch"]
    assert apply["jobs"]["apply"]["if"] == "github.ref == 'refs/heads/main'"
    assert apply["jobs"]["apply"]["environment"] == deploy["jobs"]["plan"]["environment"] == "infra"
    assert deploy["concurrency"] == apply["concurrency"] and apply["concurrency"]["cancel-in-progress"] is False
    scripts = "\n".join(step.get("run", "") for job in deploy["jobs"].values() for step in job["steps"])
    applied = "\n".join(step.get("run", "") for step in apply["jobs"]["apply"]["steps"])
    assert "${{" not in scripts + applied and "execute-change-set" not in scripts and "sam deploy" not in scripts
    # Both installs of what reaches AWS check every file against a lock with hashes.
    package = (ROOT / "scripts/ci_local.sh").read_text(encoding="utf-8")
    assert "pip install --quiet --require-hashes --only-binary :all:" in package
    assert "pip install --require-hashes --only-binary :all: -r .github/deploy/requirements.txt" in scripts


def test_the_smoke_test_asks_every_route_without_a_session(tmp_path: Path) -> None:
    script = next(s["run"] for s in workflow("apply")["jobs"]["apply"]["steps"] if s.get("name") == "Smoke test")
    outputs = [{"OutputKey": "SiteAddress", "OutputValue": "demo.example"}]
    (tmp_path / "outputs.json").write_text(json.dumps(outputs))
    # A `curl` that notes each request: the files of the site answer 200 and the API refuses.
    headers = "strict-transport-security content-security-policy x-content-type-options x-frame-options referrer-policy"
    (tmp_path / "curl").write_text(f"""#!/usr/bin/env bash
method=GET
while (($#)); do
  case $1 in
    --data) method=POST ;;
    --dump-header) printf '%s: x\\n' {headers} >"$2" ;;
    https://*) path="/${{1#https://*/}}" ;;
  esac
  shift
done
echo "$method $path" >>"$RUNNER_TEMP/requests"
if [[ $path == /api/* ]]; then printf 401; else printf 200; fi
""")
    (tmp_path / "curl").chmod(0o755)
    env = {**os.environ, "PATH": f"{tmp_path}:{os.environ['PATH']}", "RUNNER_TEMP": str(tmp_path)}

    command = ["bash", "-c", script]

    result = subprocess.run(command, cwd=ROOT, env=env, capture_output=True, text=True, timeout=30)  # noqa: S603

    assert result.returncode == 0, result.stdout + result.stderr
    template, errors = decode(str(ROOT / "templates/app.yaml"))
    assert not errors and template is not None
    routes = {
        r["Properties"]["RouteKey"] for r in template["Resources"].values() if r["Type"] == "AWS::ApiGatewayV2::Route"
    }
    assert routes <= set((tmp_path / "requests").read_text().splitlines())

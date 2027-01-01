#!/usr/bin/env bash
# Change sets of the two stacks. Usage: bash scripts/changesets.sh <function> [arguments]
#   deploy.yml: mask, require_switches, check_artifact, plan (creates change sets and never executes one)
#   apply.yml:  require_plan_id, check_run, check_artifact, mask, apply (executes one plan), site_config
# The logs, the summary and the artifacts are public: the answers of AWS and SAM go to files that are never printed or
# uploaded. Only logical IDs, resource types, actions, states and kinds of error are shown.
set -euo pipefail

readonly APP_REGION=us-east-2 EDGE_REGION=us-east-1
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

die() {
  echo "::error::$*" >&2
  exit 1
}
say() { echo "$*" | tee -a "${GITHUB_STEP_SUMMARY:-/dev/null}"; }
# A value of the deploy parameters of samconfig.toml: config <app|edge> <key>
config() {
  python3 -c 'import sys, tomllib
print(tomllib.load(open(sys.argv[1], "rb"))[sys.argv[2]]["deploy"]["parameters"][sys.argv[3]])' \
    "$ROOT/samconfig.toml" "$1" "$2"
}
region() { if [[ $1 == app ]]; then echo "$APP_REGION"; else echo "$EDGE_REGION"; fi; }
cfn() { # cfn <app|edge> <operation> [<waiter>] <arguments>
  local stack=$1 operation=("$2")
  shift 2
  if [[ ${operation[0]} == wait ]]; then
    operation+=("$1")
    shift
  fi
  aws cloudformation "${operation[@]}" --stack-name "$(config "$stack" stack_name)" --region "$(region "$stack")" "$@"
}
report() { # report <app|edge>: reasons and physical IDs can hold ARNs, so only names and kinds of error
  echo "::error::The operation on the $1 stack failed. Read the reason in the CloudFormation console."
  grep -ohE '[A-Za-z]*(Error|Exception|Denied)[A-Za-z]*' "$RUNNER_TEMP/aws.log" | sort -u | head -n 10 || true
  cfn "$1" describe-stacks --query 'Stacks[0].StackStatus' --output text 2>/dev/null || true
  cfn "$1" describe-stack-events --max-items 40 --output text \
    --query "StackEvents[?contains(ResourceStatus,'FAILED')].[LogicalResourceId,ResourceStatus]" 2>/dev/null || true
  exit 1
}

# Masks what a tool could print in another form than the secret itself. The arguments are the values that must exist.
mask() {
  local name ids id
  hide() { if [[ -n $1 ]]; then echo "::add-mask::$1"; fi; }
  for name in "$@"; do [[ -n ${!name:-} ]] || die "The secret $name is missing"; done
  hide "$(cut -d: -f5 <<<"${ROLE_ARN:-}")"
  hide "$(cut -d: -f5 <<<"${INSTANCE_KEY_ARN:-}")"
  id="${INSTANCE_KEY_ARN:-}" && hide "${id##*/}"
  id="${SAML_METADATA_URL:-}" && hide "${id##*/}"
  # Needed only with their switch on, so they may be missing. An empty string is never masked.
  for name in ORGANIZATION_ID DEVELOP_ACCOUNT_ID PRODUCTION_ACCOUNT_ID; do
    [[ ! ${!name:-} =~ [[:space:]] ]] || die "The secret $name has a space or a line break"
    hide "${!name:-}"
  done
  if [[ -n ${GROUP_IDS:-} ]]; then
    if [[ $GROUP_IDS == *$'\n'* || $GROUP_IDS == *\'* ]] || ! ids="$(jq -er '.[]' <<<"$GROUP_IDS" 2>/dev/null)"; then
      die "GROUP_IDS must be a JSON object in one line, without single quotes"
    fi
    while IFS= read -r id; do hide "$id"; done <<<"$ids"
  fi
}

# A public value of parameters/org.json.
switch() { jq -er --arg key "$1" '.[$key]' "$ROOT/parameters/org.json"; }

# A switch that is on needs its private value now, also when the stack already has an older one.
require_switches() {
  local login targets name needed=()
  login="$(switch LoginEnabled)" || die "LoginEnabled is missing in parameters/org.json"
  targets="$(switch Targets)" || die "Targets is missing in parameters/org.json"
  [[ $login != true ]] || needed+=(SAML_METADATA_URL)
  [[ $targets != practice ]] || needed+=(ORGANIZATION_ID)
  [[ $targets != develop* ]] || needed+=(DEVELOP_ACCOUNT_ID)
  [[ $targets != develop-and-production ]] || needed+=(PRODUCTION_ACCOUNT_ID)
  for name in "${needed[@]}"; do
    [[ -n ${!name:-} ]] || die "The secret $name is missing and a switch of parameters/org.json needs it"
  done
}

# Only data is taken from the artifact of the build job: the code of the functions and the files of the site.
check_artifact() { # check_artifact <directory>
  local found special
  cd "$1"
  found="$(find . -mindepth 1 -maxdepth 1 -printf '%P\n' | LC_ALL=C sort | tr '\n' ' ')"
  special="$(find . ! -type f ! -type d)"
  if [[ $found != "site src " || "$(find src -mindepth 1 -maxdepth 1 -printf '%P\n')" != backend || -n $special ]]; then
    die "The artifact holds something else than src/backend and site"
  fi
}

# NONE only for the exact "does not exist" answer.
stack_state() {
  local state
  if state="$(cfn "$1" describe-stacks --query 'Stacks[0].StackStatus' --output text 2>"$RUNNER_TEMP/aws.log")"; then
    echo "$state"
  elif grep -qF "Stack with id $(config "$1" stack_name) does not exist" "$RUNNER_TEMP/aws.log"; then
    echo NONE
  else
    die "The state of the $1 stack cannot be read"
  fi
}
change_set_type() { # change_set_type <app|edge>
  local state
  state="$(stack_state "$1")" || exit 1
  case "$state" in
    # REVIEW_IN_PROGRESS: a first change set that was never executed.
    NONE | REVIEW_IN_PROGRESS) echo CREATE ;;
    CREATE_COMPLETE | UPDATE_COMPLETE | UPDATE_ROLLBACK_COMPLETE | IMPORT_COMPLETE | IMPORT_ROLLBACK_COMPLETE)
      echo UPDATE
      ;;
    *) die "The $1 stack is in the state $state: see 'When a deployment fails' in docs/runbook.md" ;;
  esac
}

describe_change_set() { # describe_change_set <app|edge> <name>: the full answer, to a file
  cfn "$1" describe-change-set --change-set-name "$2" --output json >"$RUNNER_TEMP/$1.set.json" \
    2>"$RUNNER_TEMP/aws.log"
}

# The parameters of the template: the public values, then the private ones from the environment. A value that is missing
# is never passed empty: a new stack takes the default of the template, an existing one keeps what it has.
parameters() { # parameters <app|edge> <CREATE|UPDATE>
  local declared stored='[]'
  declared="$(awk '/^[A-Za-z]/ {inside = /^Parameters:/} inside && /^  [A-Za-z0-9]+:/ {sub(":.*", ""); print $1}' \
    "$ROOT/templates/$1.yaml" | jq -R . | jq -s .)"
  if [[ $2 == UPDATE ]]; then
    stored="$(cfn "$1" describe-stacks --query 'Stacks[0].Parameters[].ParameterKey' --output json \
      2>"$RUNNER_TEMP/aws.log")" || die "The parameters of the $1 stack cannot be read"
  fi
  jq --argjson declared "$declared" --argjson stored "$stored" '
    (with_entries(.value |= (if type == "array" then join(",") else tostring end))
      + ({AlertEmail: $ENV.ALERT_EMAIL, SamlMetadataUrl: $ENV.SAML_METADATA_URL,
          IdentityStoreId: $ENV.IDENTITY_STORE_ID, InstanceKeyArn: $ENV.INSTANCE_KEY_ARN, GroupIds: $ENV.GROUP_IDS,
          OrganizationId: $ENV.ORGANIZATION_ID, DevelopAccountId: $ENV.DEVELOP_ACCOUNT_ID, ProductionAccountId: $ENV.PRODUCTION_ACCOUNT_ID,
          DistributionId: $ENV.DISTRIBUTION_ID, SiteCertificateArn: $ENV.SITE_CERTIFICATE_ARN}
          | with_entries(select((.value // "") != "")))) as $values
    | [$declared[] as $key
        | if $values[$key] then {ParameterKey: $key, ParameterValue: $values[$key]}
          elif ($stored | index($key)) then {ParameterKey: $key, UsePreviousValue: true}
          else empty end]' "$ROOT/parameters/org.json"
}

# Creates one change set and leaves "changes" or "none" in CHANGES. It never executes it.
create_change_set() { # create_change_set <app|edge> <name> <template argument>...
  local stack=$1 name=$2 type tags
  shift 2
  type="$(change_set_type "$stack")" || exit 1
  parameters "$stack" "$type" >"$RUNNER_TEMP/$stack.parameters.json"
  tags="$(config "$stack" tags | jq -R '[split(" ")[] | split("=") | {Key: .[0], Value: .[1]}]')"
  cfn "$stack" create-change-set --change-set-name "$name" --change-set-type "$type" \
    --parameters "file://$RUNNER_TEMP/$stack.parameters.json" --tags "$tags" "$@" \
    >/dev/null 2>"$RUNNER_TEMP/aws.log" || report "$stack"
  # A change set without changes ends as FAILED, so the answer decides and not the waiter.
  cfn "$stack" wait change-set-create-complete --change-set-name "$name" >/dev/null 2>&1 || true
  describe_change_set "$stack" "$name" || report "$stack"
  if jq -e '.Status == "FAILED" and ((.StatusReason // "")
      | test("didn.t contain changes|No updates are to be performed"))' "$RUNNER_TEMP/$stack.set.json" >/dev/null; then
    CHANGES=none
  elif jq -e '.Status == "CREATE_COMPLETE" and .NextToken == null' "$RUNNER_TEMP/$stack.set.json" >/dev/null; then
    CHANGES=changes
  else
    cp "$RUNNER_TEMP/$stack.set.json" "$RUNNER_TEMP/aws.log"
    report "$stack"
  fi
}

# Logical ID, type, action and replacement, and nothing else of the answer.
show_changes() { # show_changes <app|edge>
  local id type action replacement flag flagged=0
  say ""
  say "### $(config "$1" stack_name)"
  say ""
  say "| Logical ID | Type | Action | Replacement | Attention |"
  say "|---|---|---|---|---|"
  while IFS=$'\t' read -r id type action replacement; do
    [[ $id =~ ^[A-Za-z0-9]+$ ]] || id="?"
    [[ $type =~ ^[A-Za-z0-9:_-]+$ ]] || type="?"
    [[ $action =~ ^(Add|Modify|Remove|Import|Dynamic)$ ]] || action="?"
    [[ $replacement =~ ^(True|False|Conditional|-)$ ]] || replacement="?"
    flag=""
    [[ $replacement != Conditional ]] || flag="**MAY BE REPLACED**"
    [[ $replacement != True ]] || flag="**REPLACED**"
    [[ $action != Remove ]] || flag="**DELETED**"
    [[ -z $flag ]] || flagged=$((flagged + 1))
    say "| $id | $type | $action | $replacement | $flag |"
  done < <(jq -r '.Changes[].ResourceChange
    | [.LogicalResourceId, .ResourceType, .Action, (.Replacement // "-")] | @tsv' "$RUNNER_TEMP/$1.set.json")
  if ((flagged > 0)); then
    echo "::warning::$flagged resources of the $1 stack are deleted or replaced, or may be. Read the summary."
    say ""
    say "**WARNING: $flagged resources are deleted or replaced, or may be.**"
  fi
}

output_of() { jq -r --arg key "$1" '(. // [])[] | select(.OutputKey == $key) | .OutputValue'; }

# Absent is only: no edge stack, or no such output. Only the stages "none" and "prepare" go on without the certificate:
# after them, the application stack would keep an old ARN, which NoEcho hides. A failed read stops the plan.
export_site_certificate() {
  local state outputs stage
  SITE_CERTIFICATE_ARN=""
  stage="$(switch AddressStage)" || die "AddressStage is missing in parameters/org.json"
  state="$(stack_state edge)" || exit 1
  if [[ $state != NONE && $state != REVIEW_IN_PROGRESS ]]; then
    outputs="$(cfn edge describe-stacks --query 'Stacks[0].Outputs' --output json 2>"$RUNNER_TEMP/aws.log")" ||
      die "The certificate of the site cannot be read"
    SITE_CERTIFICATE_ARN="$(output_of SiteCertificateArn <<<"$outputs")"
  fi
  if [[ -n $SITE_CERTIFICATE_ARN ]]; then
    echo "::add-mask::$SITE_CERTIFICATE_ARN"
  elif [[ $stage != none && $stage != prepare ]]; then
    die "The edge stack gives no certificate of the site: AddressStage must be prepare first"
  fi
  export SITE_CERTIFICATE_ARN
}

distribution_of_app() {
  jq -er '.[] | select(.OutputKey == "DistributionId") | .OutputValue' "$RUNNER_TEMP/outputs.json"
}

artifacts_bucket() {
  aws ssm get-parameter --name /addons/org/sam-artifacts/bucket-name --region "$APP_REGION" \
    --query Parameter.Value --output text 2>"$RUNNER_TEMP/aws.log" ||
    die "The artifacts bucket of the accounts baseline cannot be read"
}
# The bucket belongs to another repository: the code is read back and its digest is of these bytes.
download_code() { # download_code <bucket> <key>: to code.zip
  aws s3 cp "s3://$1/$2" "$RUNNER_TEMP/code.zip" --region "$APP_REGION" --only-show-errors \
    >"$RUNNER_TEMP/aws.log" 2>&1 || die "The code of the functions cannot be read from the artifacts bucket"
}
code_digest() { sha256sum "$RUNNER_TEMP/code.zip" | cut -d' ' -f1; }
# Exactly the files of the build, each once.
require_build_code() {
  python3 - "$RUNNER_TEMP/code.zip" "$ROOT/src/backend" <<'PY' || die "The stored code is not the code of the build"
import pathlib, sys, zipfile

source = pathlib.Path(sys.argv[2])
built = {path.relative_to(source).as_posix(): path.read_bytes() for path in source.rglob("*") if path.is_file()}
with zipfile.ZipFile(sys.argv[1]) as archive:
    names = [name for name in archive.namelist() if not name.endswith("/")]
    stored = {name: archive.read(name) for name in names}
sys.exit(not built or len(names) != len(stored) or stored != built)
PY
}
# CloudFormation read the template from the bucket too: it must be the local one, whose code was checked. Only final
# line breaks are ignored.
require_packaged_template() { # require_packaged_template <change set>
  local read
  cfn app get-template --change-set-name "$1" --template-stage Original --output json \
    >"$RUNNER_TEMP/app.template.json" 2>"$RUNNER_TEMP/aws.log" || report app
  read="$(jq -er '.TemplateBody | strings' "$RUNNER_TEMP/app.template.json")" ||
    die "The template of the change set cannot be read"
  [[ $read == "$(<"$RUNNER_TEMP/app.packaged.yaml")" ]] ||
    die "The template of the change set is not the packaged one: run deploy again and find out who wrote to the bucket"
}
# "key<TAB>digest" of each code object that the packaged template names, into a JSON object.
packaged_code() { # packaged_code <bucket> <prefix>
  local uris uri key code='{}'
  uris="$(awk '$1 == "CodeUri:" {print $2}' "$RUNNER_TEMP/app.packaged.yaml" | LC_ALL=C sort -u)"
  [[ -n $uris ]] || die "The packaged template names no code"
  while IFS= read -r uri; do
    [[ $uri == "s3://$1/$2/"* ]] || die "The packaged template names code outside the upload"
    key="${uri#"s3://$1/"}"
    download_code "$1" "$key"
    require_build_code
    code="$(jq -c --arg key "$key" --arg digest "$(code_digest)" '.[$key] = $digest' <<<"$code")"
  done <<<"$uris"
  echo "$code"
}
# Before anything is executed: CloudFormation takes the code from the bucket, so it must still be that of the plan.
require_planned_code() { # require_planned_code <record>
  local bucket key digest
  jq -e '.code | type == "object" and length > 0
    and all(.[]; type == "string" and test("^[0-9a-f]{64}$"))' "$1" >/dev/null ||
    die "The plan record has no digest of the code: run deploy again"
  bucket="$(artifacts_bucket)" || exit 1
  echo "::add-mask::$bucket"
  while IFS=$'\t' read -r key digest; do
    download_code "$bucket" "$key"
    [[ $(code_digest) == "$digest" ]] ||
      die "The code in the artifacts bucket changed after the plan. Nothing was executed: run deploy again"
  done < <(jq -r '.code | to_entries[] | [.key, .value] | @tsv' "$1")
}

plan() {
  local id="plan-${GITHUB_SHA:?}-${GITHUB_RUN_NUMBER:?}-${GITHUB_RUN_ATTEMPT:?}" bucket key app edge=after-app
  local prefix capabilities type state code CHANGES DISTRIBUTION_ID=""
  cd "$ROOT"
  require_plan_id "$id"
  require_switches
  export_site_certificate
  bucket="$(artifacts_bucket)" || exit 1
  echo "::add-mask::$bucket"
  prefix="$(config app s3_prefix)"
  capabilities="$(config app capabilities)"
  sam package --template-file templates/app.yaml --s3-bucket "$bucket" --s3-prefix "$prefix" \
    --region "$APP_REGION" --output-template-file "$RUNNER_TEMP/app.packaged.yaml" --no-progressbar --force-upload \
    >"$RUNNER_TEMP/aws.log" 2>&1 || report app
  code="$(packaged_code "$bucket" "$prefix")" || exit 1
  # The packaged template can be larger than what a request takes: it goes through the bucket.
  key="$prefix/$id.template"
  aws s3 cp "$RUNNER_TEMP/app.packaged.yaml" "s3://$bucket/$key" --sse AES256 --region "$APP_REGION" \
    --only-show-errors >"$RUNNER_TEMP/aws.log" 2>&1 || report app

  say "## Plan"
  create_change_set app "$id" --capabilities "$capabilities" \
    --template-url "https://$bucket.s3.$APP_REGION.amazonaws.com/$key"
  app=$CHANGES
  [[ $app != changes ]] || require_packaged_template "$id"
  if [[ $app == changes ]]; then show_changes app; else say "" && say "Application stack: no changes."; fi

  # The edge stack needs the distribution of the application stack, which does not exist before its first creation.
  # A failed read stops here: it must never pass for a stack that does not exist.
  type="$(change_set_type app)" || exit 1
  if [[ $type == UPDATE ]]; then
    cfn app describe-stacks --query 'Stacks[0].Outputs' --output json >"$RUNNER_TEMP/outputs.json" \
      2>"$RUNNER_TEMP/aws.log" || report app
    # Empty for a stack without outputs, as the import of the runbook leaves it.
    DISTRIBUTION_ID="$(output_of DistributionId <"$RUNNER_TEMP/outputs.json")"
  fi
  state="$(stack_state edge)" || exit 1
  if [[ -n $DISTRIBUTION_ID ]]; then
    export DISTRIBUTION_ID
    create_change_set edge "$id" --template-body "file://$ROOT/templates/edge.yaml"
    edge=$CHANGES
    if [[ $edge == changes ]]; then show_changes edge; else say "" && say "Edge stack: no changes."; fi
  elif [[ $state == NONE || $state == REVIEW_IN_PROGRESS ]]; then
    say ""
    say "**Edge stack: FIRST DEPLOYMENT, not reviewable now.** It needs an output of the application stack. \`apply\`"
    say "creates its change set after the application stack and executes it at once. It holds these resources:"
    say ""
    awk '/^[A-Za-z]/ {inside = /^Resources:/}
      inside && /^  [A-Za-z0-9]+:/ {sub(":.*", ""); name = $1; kind = ""}
      inside && /^    Type:/ {kind = $2; print "- " name " (" kind ")"}
      inside && /^    Condition:/ {print "  (only with " $2 ")"}' templates/edge.yaml |
      tee -a "${GITHUB_STEP_SUMMARY:-/dev/null}"
  else
    # It exists, so it only changes after a review.
    edge=none
    say ""
    say "Edge stack: not planned, the application stack has no distribution yet. After \`apply\`, run \`deploy\` again."
  fi
  mkdir -p "$RUNNER_TEMP/plan"
  jq -n --arg plan "$id" --arg app "$app" --arg edge "$edge" --argjson code "$code" \
    '{plan: $plan, app: $app, edge: $edge, code: $code}' >"$RUNNER_TEMP/plan/plan.json"
  say ""
  [[ $app != none || $edge != none ]] || say "Nothing to change in the stacks. \`apply\` publishes the site."
  say "Nothing was executed. To apply it, run the workflow \`apply\` on \`main\` with: \`$id\`"
}

require_plan_id() {
  [[ $1 =~ ^plan-([0-9a-f]{40})-[1-9][0-9]{0,8}-[1-9][0-9]{0,2}$ ]] ||
    die "The plan must be plan-<40 character commit SHA>-<run number>-<attempt>, as the deploy run shows it"
  [[ ${BASH_REMATCH[1]} == "${GITHUB_SHA:?}" ]] || die "The plan is of another commit than main: run deploy again"
}

# The plan is of a successful deploy run of this repository on main, of the head of main, and the newest one.
check_run() { # check_run <plan>
  local runs head run attempt
  require_plan_id "$1"
  IFS=- read -r _ _ run attempt <<<"$1"
  head="$(gh api "repos/${GITHUB_REPOSITORY:?}/commits/main" --jq .sha)" || die "The head of main cannot be read"
  [[ $head == "$GITHUB_SHA" ]] || die "main moved after this run started: run deploy again"
  runs="$(gh api "repos/$GITHUB_REPOSITORY/actions/workflows/deploy.yml/runs?branch=main&per_page=50")" ||
    die "The runs of deploy cannot be read"
  jq -e --argjson run "$run" 'all(.workflow_runs[]; .run_number <= $run)' <<<"$runs" >/dev/null ||
    die "There is a newer deploy run: apply the plan of the newest one"
  jq -er --argjson run "$run" --argjson attempt "$attempt" --arg sha "$GITHUB_SHA" --arg repo "$GITHUB_REPOSITORY" '
    .workflow_runs[] | select(.run_number == $run and .run_attempt == $attempt and .head_sha == $sha
      and .head_branch == "main" and (.event == "push" or .event == "workflow_dispatch")
      and .status == "completed" and .conclusion == "success"
      and .repository.full_name == $repo and .head_repository.full_name == $repo) | "run-id=\(.id)"' <<<"$runs" \
    >>"${GITHUB_OUTPUT:?}" || die "No successful deploy run on main matches this plan"
}

require_available() { # require_available <app|edge> <plan>
  if ! describe_change_set "$1" "$2" ||
    ! jq -e '.Status == "CREATE_COMPLETE" and .ExecutionStatus == "AVAILABLE"' "$RUNNER_TEMP/$1.set.json" >/dev/null; then
    die "The change set of the $1 stack is not available (executed or replaced): run deploy again"
  fi
}
execute_change_set() { # execute_change_set <app|edge> <plan>
  local state waiter='stack-update-complete'
  state="$(stack_state "$1")" || exit 1
  [[ $state != REVIEW_IN_PROGRESS ]] || waiter='stack-create-complete'
  cfn "$1" execute-change-set --change-set-name "$2" >/dev/null 2>"$RUNNER_TEMP/aws.log" || report "$1"
  cfn "$1" wait "$waiter" >/dev/null 2>"$RUNNER_TEMP/aws.log" || report "$1"
  echo "Stack of $1 deployed"
}

# Against accidental deletion, set on every apply. A refusal ends it in red.
protect() { # protect <app|edge>
  cfn "$1" update-termination-protection --enable-termination-protection >/dev/null 2>"$RUNNER_TEMP/aws.log" ||
    report "$1"
}

# config.json of the site: exactly these three fields. A closed portal has an empty client_id.
site_config() { # site_config <outputs file>
  local domain client mode login
  login="$(switch LoginEnabled)" || die "LoginEnabled is missing in parameters/org.json"
  # Assigned first: a failure inside the arguments of a command would not stop the script.
  domain="$(output_of LoginDomain <"$1")"
  client="$(output_of ClientId <"$1")"
  mode="$(output_of Mode <"$1")"
  [[ -n $domain && -n $mode && ($login != true || -n $client) ]] || die "An output that config.json needs is empty"
  jq -n --arg domain "$domain" --arg client "$client" --arg mode "$mode" \
    '{login_domain: $domain, client_id: $client, mode: $mode}'
}

# "confirmed" or "pending" for the email of the topic of attempts. The answers of AWS hold the address.
email_state() {
  local state topic found
  state="$(stack_state app)" || exit 1
  if [[ $state == NONE || $state == REVIEW_IN_PROGRESS ]]; then
    echo pending
    return
  fi
  topic="$(cfn app describe-stack-resource --logical-resource-id AttemptsTopic --output text \
    --query StackResourceDetail.PhysicalResourceId 2>"$RUNNER_TEMP/aws.log")" || die "The topic cannot be read"
  found="$(aws sns list-subscriptions-by-topic --topic-arn "$topic" --region "$APP_REGION" --output json \
    2>"$RUNNER_TEMP/aws.log")" || die "The subscriptions of the topic cannot be read"
  if jq -e '[.Subscriptions[] | select(.Protocol == "email") | .SubscriptionArn]
      | length > 0 and all(startswith("arn:"))' <<<"$found" >/dev/null; then
    echo confirmed
  else
    echo pending
  fi
}

# Executes the change sets of one plan and leaves the outputs of the application stack in outputs.json.
apply() { # apply <plan>
  local record="$RUNNER_TEMP/plan/plan.json" app edge state used distribution targets email CHANGES
  require_plan_id "$1"
  jq -e --arg plan "$1" '.plan == $plan and (.app | IN("changes", "none"))
    and (.edge | IN("changes", "none", "after-app"))' "$record" >/dev/null || die "The plan record does not match"
  app="$(jq -r .app "$record")"
  edge="$(jq -r .edge "$record")"
  # Without a review only an edge stack that does not exist yet.
  if [[ $edge == after-app ]]; then
    state="$(stack_state edge)" || exit 1
    [[ $state == NONE || $state == REVIEW_IN_PROGRESS ]] || die "The edge stack exists now: run deploy again"
  fi
  # No account is connected while the notices of its changes would reach nobody: stops before anything runs.
  targets="$(switch Targets)" || die "Targets is missing in parameters/org.json"
  if [[ $targets != none ]]; then
    email="$(email_state)" || exit 1
    say "Email of the attempts: $email"
    [[ $email == confirmed ]] || die "Confirm the email first (docs/runbook.md). Nothing was executed"
  fi
  # Everything is checked before anything is executed.
  [[ $app != changes ]] || require_planned_code "$record"
  [[ $edge != changes ]] || require_available edge "$1"
  if [[ $app == changes ]]; then
    require_available app "$1"
    # A new subscription waits for its confirmation: never with an account connected.
    if [[ $targets != none ]] && jq -e 'any(.Changes[].ResourceChange; .LogicalResourceId == "AttemptsSubscription")' \
      "$RUNNER_TEMP/app.set.json" >/dev/null; then
      die "The email subscription would change: change the email with Targets=none. Nothing was executed"
    fi
    execute_change_set app "$1"
  fi
  cfn app describe-stacks --query 'Stacks[0].Outputs' --output json >"$RUNNER_TEMP/outputs.json" \
    2>"$RUNNER_TEMP/aws.log" || report app
  protect app
  distribution="$(distribution_of_app)"

  if [[ $edge == after-app ]]; then
    say "First deployment: the edge change set is created and executed now."
    DISTRIBUTION_ID=$distribution
    export DISTRIBUTION_ID
    create_change_set edge "$1" --template-body "file://$ROOT/templates/edge.yaml"
    if [[ $CHANGES == changes ]]; then
      show_changes edge
      execute_change_set edge "$1"
    fi
    protect edge
    report_email
    return 0
  fi
  # The edge stack was planned with the distribution of that moment.
  if [[ $edge == changes ]]; then
    used="$(jq -r '.Parameters[] | select(.ParameterKey == "DistributionId") | .ParameterValue' \
      "$RUNNER_TEMP/edge.set.json")"
  else
    used="$(cfn edge describe-stacks --output text 2>"$RUNNER_TEMP/aws.log" \
      --query "Stacks[0].Parameters[?ParameterKey=='DistributionId'].ParameterValue")" || report edge
  fi
  [[ $used == "$distribution" ]] ||
    die "The distribution changed after the edge stack was planned: run deploy again, then apply"
  [[ $edge != changes ]] || execute_change_set edge "$1"
  protect edge
  report_email
}

report_email() {
  local email
  email="$(email_state)" || exit 1
  say "Email of the attempts: $email"
}

"$@"

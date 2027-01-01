#!/usr/bin/env bash
# The checks of the CI. Usage: bash scripts/ci_local.sh [job]; without a job, all of them.
# Jobs: lint types imports test frontend iac workflows. "versions" prints the toolchain versions.
# A job skips only while the folder that it checks does not exist, and says so.
# "package" builds what the deploy workflow publishes into dist/; it is not one of the checks.
# Python tools are pinned in requirements-dev.txt; a local .venv is used when it exists. The deploy workflow installs
# from the hash locks instead: .github/deploy/requirements.txt (tools) and src/backend/requirements.txt (functions).
set -euo pipefail

readonly PYTHON_VERSION="3.14"
readonly FLUTTER_VERSION="3.50.1"
readonly JOBS=(lint types imports test frontend iac workflows)
readonly BACKEND_DIR="src/backend"
readonly FRONTEND_DIR="src/frontend"

cd "$(dirname "${BASH_SOURCE[0]}")/.."
if [[ -d .venv/bin ]]; then
  PATH="$PWD/.venv/bin:$PATH"
fi
export SAM_CLI_TELEMETRY=0

skip() {
  echo "skipped: $1 does not exist yet"
}

# Tests of the templates can exist before the backend.
first_test_file() {
  if [[ -d tests ]]; then
    find tests -name 'test_*.py' -print -quit
  fi
}

job_versions() {
  echo "python-version=$PYTHON_VERSION"
  echo "flutter-version=$FLUTTER_VERSION"
}

job_lint() {
  ruff check .
  ruff format --check .
}

job_types() {
  local targets=()
  if [[ -d $BACKEND_DIR ]]; then
    targets+=("$BACKEND_DIR")
  fi
  if [[ -n $(first_test_file) ]]; then
    targets+=(tests)
  fi
  if ((${#targets[@]} == 0)); then
    skip "$BACKEND_DIR (and no test in tests/)"
    return
  fi
  mypy "${targets[@]}"
}

job_imports() {
  if [[ ! -d $BACKEND_DIR ]]; then
    skip "$BACKEND_DIR"
    return
  fi
  PYTHONPATH=$BACKEND_DIR lint-imports
}

job_test() {
  if [[ -d $BACKEND_DIR ]]; then
    timeout 600 python -m pytest -q --cov --cov-report=term
  elif [[ -n $(first_test_file) ]]; then
    timeout 600 python -m pytest -q
  else
    skip "$BACKEND_DIR (and no test in tests/)"
  fi
}

require_flutter() {
  if [[ $(flutter --version 2>/dev/null) != "Flutter $FLUTTER_VERSION "* ]]; then
    echo "error: Flutter $FLUTTER_VERSION is required" >&2
    return 1
  fi
}

job_frontend() {
  if [[ ! -d $FRONTEND_DIR ]]; then
    skip "$FRONTEND_DIR"
    return
  fi
  require_flutter
  (
    cd "$FRONTEND_DIR"
    flutter pub get --enforce-lockfile
    flutter analyze
    dart format --output=none --set-exit-if-changed .
    timeout 900 flutter test --coverage
    # The encryption runs in Chrome; a page cannot read the shared case itself.
    timeout 600 flutter test --platform chrome test/browser \
      --dart-define=ENVELOPE_CASE="$(base64 -w0 ../../tests/cases/envelope.json)" \
      --dart-define=CHANGE_CASES="$(base64 -w0 ../../tests/cases/changes.json)"
    # At least 85 % of the logic of the site (constitution 6). The two files that need a
    # browser (web_envelope, web_browser) are covered by the Chrome tests and not counted here.
    awk -F: '/^SF:/{logic = $2 ~ /^lib\/(api|config|crypto|session)\//} logic && /^LF:/{all += $2} logic && /^LH:/{hit += $2}
      END {share = all ? 100 * hit / all : 0; printf "logic coverage: %.1f %%\n", share; exit share < 85}' coverage/lcov.info
    flutter build web --release --no-web-resources-cdn
  )
}

# Only what needs a build: the backend with its dependencies and the web build. Templates and parameters come from the
# checkout of the job that deploys. It runs without AWS access or secrets.
job_package() {
  require_flutter
  rm -rf dist
  (
    cd "$FRONTEND_DIR"
    flutter pub get --enforce-lockfile
    flutter build web --release --no-web-resources-cdn
  )
  # Not "sam build": it cannot install cryptography for arm64 from another architecture and keep the hashes. This is the
  # pip command of AWS for a zip of Lambda, and every file is checked against src/backend/requirements.txt.
  mkdir -p dist/src/backend dist/site
  python -m pip install --quiet --require-hashes --only-binary :all: --implementation cp \
    --python-version "$PYTHON_VERSION" --platform manylinux2014_aarch64 --platform manylinux_2_28_aarch64 \
    --platform manylinux_2_34_aarch64 --target dist/src/backend -r "$BACKEND_DIR/requirements.txt"
  cp -r "$BACKEND_DIR/secrets_portal" "$BACKEND_DIR/services" dist/src/backend/
  find dist/src/backend -name __pycache__ -type d -prune -exec rm -rf {} +
  cp -r "$FRONTEND_DIR/build/web/." dist/site/
}

job_iac() {
  local template region
  if [[ ! -d templates ]]; then
    skip templates
    return
  fi
  for template in templates/*.yaml; do
    region="us-east-2"
    if [[ $template == templates/edge.yaml ]]; then
      region="us-east-1"
    fi
    cfn-lint --regions "$region" --template "$template"
    sam validate --lint --region "$region" --template-file "$template"
  done
}

job_workflows() {
  actionlint
  shellcheck scripts/*.sh
}

if (($# > 1)); then
  echo "usage: $0 [job]" >&2
  exit 2
fi
if (($# == 1)); then
  if [[ " ${JOBS[*]} versions package " != *" $1 "* ]]; then
    echo "error: unknown job '$1' (jobs: ${JOBS[*]})" >&2
    exit 2
  fi
  "job_$1"
else
  for job in "${JOBS[@]}"; do
    echo "== $job"
    "job_$job"
  done
fi

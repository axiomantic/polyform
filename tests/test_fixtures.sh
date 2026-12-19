#!/usr/bin/env bash
# tests/test_fixtures.sh - Polyform Composable Matrix Fixture Verification Harness
set -euo pipefail

# must <command...>: run an assertion, naming the failed command on stderr.
must() {
  "$@" || { echo "ERROR: assertion failed: $*" >&2; exit 1; }
}

# init_fixture_git <dir>: set hermetic repo-local git identity and an empty
# baseline commit so HEAD exists (Nimble 0.16+ fails readPackageInfo on unborn
# git repos) while leaving scaffolded files unstaged for onboarding checks.
init_fixture_git() {
  local dir="$1"
  git -C "${dir}" config user.name "Polyform Fixture"
  git -C "${dir}" config user.email "fixture@polyform.invalid"
  git -C "${dir}" commit --allow-empty -q -m "chore: initial fixture baseline"
}

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

export PATH="${HOME}/.nimble/bin:${PATH}"

TARGET_FIXTURE="${1:-all}"
MODE="${2:-all}" # all | test | lint

# Map legacy flavor names to composable fixture targets
case "${TARGET_FIXTURE}" in
  pure_nim)
    TARGET_FIXTURE="fixture-pure-nim"
    ;;
  nim_ts_wasm)
    TARGET_FIXTURE="fixture-nim-ts"
    ;;
  nim_python_wheel)
    TARGET_FIXTURE="fixture-nim-py"
    ;;
  headerkit_binding)
    TARGET_FIXTURE="fixture-nim-c"
    ;;
esac

if [[ "${TARGET_FIXTURE}" == "all" ]]; then
  FIXTURES=(
    "fixture-pure-nim"
    "fixture-pure-py"
    "fixture-pure-ts"
    "fixture-nim-ts"
    "fixture-nim-py"
    "fixture-nim-c"
    "fixture-embedded-nim"
    "fixture-krun-gpu"
  )
else
  FIXTURES=("${TARGET_FIXTURE}")
fi

FIXTURE_DIR="$(mktemp -d /tmp/polyform-fixtures-XXXXXX)"
trap 'rm -rf "${FIXTURE_DIR}"' EXIT

echo "=== [POLYFORM ROOT HARNESS] Starting Composable Fixture Matrix Verification ==="
echo "Target Fixtures: ${FIXTURES[*]}"
echo "Mode           : ${MODE}"
echo "Repository Root: ${REPO_ROOT}"
echo "Staging Root   : ${FIXTURE_DIR}"

for FIXTURE in "${FIXTURES[@]}"; do
  echo ""
  echo "======================================================================"
  echo ">>> [FIXTURE] Rendering & Verifying: ${FIXTURE}"
  echo "======================================================================"

  DEST="${FIXTURE_DIR}/${FIXTURE}"
  REPO_SLUG="${FIXTURE}"
  PKG_SLUG="${FIXTURE//-/_}"

  # Default facet flags
  HAS_NIM=false
  HAS_PYTHON=false
  HAS_TYPESCRIPT=false
  HAS_C_CPP=false
  HAS_EMBEDDED=false
  DOCS_ENGINE="none"
  TS_BRIDGE="none"
  PYTHON_BRIDGE="none"
  C_BINDING="none"
  CI_GPU_RUNNER="none"

  case "${FIXTURE}" in
    fixture-pure-nim)
      HAS_NIM=true
      DOCS_ENGINE="starlight"
      ;;
    fixture-pure-py)
      HAS_PYTHON=true
      ;;
    fixture-pure-ts)
      HAS_TYPESCRIPT=true
      ;;
    fixture-nim-ts)
      HAS_NIM=true
      HAS_TYPESCRIPT=true
      TS_BRIDGE="wasm"
      ;;
    fixture-nim-py)
      HAS_NIM=true
      HAS_PYTHON=true
      PYTHON_BRIDGE="naganim"
      ;;
    fixture-nim-c)
      HAS_NIM=true
      HAS_C_CPP=true
      C_BINDING="headerkit"
      ;;
    fixture-embedded-nim)
      HAS_NIM=true
      HAS_C_CPP=true
      C_BINDING="headerkit"
      HAS_EMBEDDED=true
      ;;
    fixture-krun-gpu)
      HAS_NIM=true
      CI_GPU_RUNNER="krun_apple_silicon"
      ;;
    *)
      echo "ERROR: Unknown fixture profile: ${FIXTURE}" >&2
      exit 1
      ;;
  esac

  COPIER_ARGS=(
    --vcs-ref=HEAD --trust --defaults
    -d project_name="Fixture ${FIXTURE}"
    -d repo_name="${REPO_SLUG}"
    -d package_name="${PKG_SLUG}"
    -d has_nim="${HAS_NIM}"
    -d has_python="${HAS_PYTHON}"
    -d has_typescript="${HAS_TYPESCRIPT}"
    -d has_c_cpp="${HAS_C_CPP}"
    -d has_embedded="${HAS_EMBEDDED}"
    -d docs_engine="${DOCS_ENGINE}"
    -d ci_gpu_runner="${CI_GPU_RUNNER}"
  )

  if [[ "${HAS_TYPESCRIPT}" == "true" && "${HAS_NIM}" == "true" ]]; then
    COPIER_ARGS+=(-d ts_bridge_strategy="${TS_BRIDGE}")
  fi
  if [[ "${HAS_PYTHON}" == "true" && "${HAS_NIM}" == "true" ]]; then
    COPIER_ARGS+=(-d python_bridge_strategy="${PYTHON_BRIDGE}")
  fi
  if [[ "${HAS_C_CPP}" == "true" && "${HAS_NIM}" == "true" ]]; then
    COPIER_ARGS+=(-d c_binding_strategy="${C_BINDING}")
  fi

  uvx copier copy "${COPIER_ARGS[@]}" "${REPO_ROOT}" "${DEST}"
  init_fixture_git "${DEST}"

  echo ">>> [VERIFY] Checking universal configuration files and hooks..."
  test -f "${DEST}/.copier-answers.yml"
  test -f "${DEST}/.github/workflows/ci.yml"
  test -f "${DEST}/NEXT_STEPS.md"
  test -f "${DEST}/.momus.yaml"
  test -f "${DEST}/.github/renovate.json"
  test -f "${DEST}/.envrc"
  grep -q "WORKSPACE_HASH=" "${DEST}/.envrc"
  grep -q "CACHE_ROOT=" "${DEST}/.envrc"
  grep -q "^\.\*$" "${DEST}/.gitignore"
  grep -q "^!\.gitignore$" "${DEST}/.gitignore"
  grep -q "^!\.envrc$" "${DEST}/.gitignore"
  grep -q "garden\.toml" "${DEST}/.gitignore"

  # Facet-specific .envrc controls
  if [[ "${HAS_NIM}" == "true" ]]; then
    grep -q 'NIMCACHE="\$PROJECT_ROOT/nimcache"' "${DEST}/.envrc"
  else
    test $(grep -c "NIMCACHE=" "${DEST}/.envrc") -eq 0
  fi
  if [[ "${HAS_PYTHON}" == "true" ]]; then
    grep -q "UV_LINK_MODE=" "${DEST}/.envrc"
    grep -q "VIRTUAL_ENV=" "${DEST}/.envrc"
  else
    test $(grep -c "UV_LINK_MODE=" "${DEST}/.envrc") -eq 0
  fi
  if [[ "${HAS_TYPESCRIPT}" == "true" ]]; then
    grep -q "node_modules/.bin" "${DEST}/.envrc"
  else
    test $(grep -c "node_modules/.bin" "${DEST}/.envrc") -eq 0
  fi
  if [[ "${HAS_C_CPP}" == "true" || "${HAS_NIM}" == "true" ]]; then
    grep -q 'CCACHE_BASEDIR="\$PROJECT_ROOT"' "${DEST}/.envrc"
    grep -q "CCACHE_NOHASHDIR=1" "${DEST}/.envrc"
  else
    test $(grep -c "CCACHE_BASEDIR" "${DEST}/.envrc") -eq 0
  fi
  test ! -f "${DEST}/.github/dependabot.yml"
  test ! -f "${DEST}/.github/workflows/dependabot-verify.yml"
  test -f "${DEST}/.github/workflows/renovate-verify.yml"
  test ! -f "${REPO_ROOT}/.github/dependabot.yml"
  test ! -f "${REPO_ROOT}/.github/workflows/dependabot-verify.yml"
  test -f "${REPO_ROOT}/.github/workflows/renovate-verify.yml"

  python3 -c '
import json, os, re, tempfile

def validate_renovate(path, *, expect_nimble_rule=False, expect_polyform_rule=False):
    with open(path, "r") as f:
        data = json.load(f)
    assert "extends" in data, f"{path} missing extends"
    assert "config:recommended" in data["extends"], f"{path} missing config:recommended"
    rs = data.get("rangeStrategy")
    assert rs == "update-lockfile", f"{path} expected rangeStrategy=update-lockfile, got {rs}"
    assert "customManagers" in data, f"{path} missing customManagers"
    for cm in data["customManagers"]:
        for s in cm.get("matchStrings", []):
            py_s = re.sub(r"\(\?<([a-zA-Z0-9_]+)>", r"(?P<\1>", s)
            re.compile(py_s)
    rules = data.get("packageRules", [])
    if expect_polyform_rule:
        assert any("axiomantic/polyform" in r.get("matchPackageNames", []) for r in rules), (
            f"{path} missing axiomantic/polyform packageRule"
        )
    if expect_nimble_rule:
        assert any(
            "**/*.nimble" in r.get("matchFileNames", []) and r.get("rangeStrategy") == "update-lockfile"
            for r in rules
        ), f"{path} missing **/*.nimble update-lockfile packageRule"

def assert_no_dependabot(repo_dir):
    dep_yml = os.path.join(repo_dir, ".github", "dependabot.yml")
    assert not os.path.exists(dep_yml), f"{dep_yml} must not exist in Renovate-only mode"

assert_no_dependabot("'"${DEST}"'")
assert_no_dependabot("'"${REPO_ROOT}"'")
validate_renovate("'"${DEST}"'/.github/renovate.json", expect_nimble_rule=True, expect_polyform_rule=True)
validate_renovate("'"${REPO_ROOT}"'/.github/renovate.json")

# Negative controls: exercise the same validators against invalid inputs
with tempfile.TemporaryDirectory() as td:
    os.makedirs(os.path.join(td, ".github"), exist_ok=True)
    with open(os.path.join(td, ".github", "dependabot.yml"), "w") as f:
        f.write("version: 2\n")
    try:
        assert_no_dependabot(td)
        raise AssertionError("Expected assert_no_dependabot to reject re-introduced dependabot.yml")
    except AssertionError as e:
        assert "must not exist" in str(e)

    bad_json = os.path.join(td, "bad.json")
    with open(bad_json, "w") as f:
        f.write("{invalid json")
    try:
        validate_renovate(bad_json)
        raise AssertionError("Expected validate_renovate to reject invalid JSON")
    except json.JSONDecodeError:
        pass

    bad_regex = os.path.join(td, "bad_regex.json")
    with open(bad_regex, "w") as f:
        json.dump({
            "extends": ["config:recommended"],
            "rangeStrategy": "update-lockfile",
            "customManagers": [{"customType": "regex", "matchStrings": ["(?<unclosed"]}]
        }, f)
    try:
        validate_renovate(bad_regex)
        raise AssertionError("Expected validate_renovate to reject invalid regex")
    except re.error:
        pass

    bad_strategy = os.path.join(td, "bad_strategy.json")
    with open(bad_strategy, "w") as f:
        json.dump({"extends": ["config:recommended"], "rangeStrategy": "bump", "customManagers": []}, f)
    try:
        validate_renovate(bad_strategy)
        raise AssertionError("Expected validate_renovate to reject non-update-lockfile rangeStrategy")
    except AssertionError as e:
        assert "update-lockfile" in str(e)

print("Renovate configuration and negative controls validated successfully.")
'
  npx --yes --package renovate renovate-config-validator "${DEST}/.github/renovate.json"
  npx --yes --package renovate renovate-config-validator "${REPO_ROOT}/.github/renovate.json"

  grep -q "update-template:" "${DEST}/justfile"
  grep -E -q "^finish-onboarding.*:" "${DEST}/justfile"
  grep -E -q "^finish-onboarding.*:" "${REPO_ROOT}/justfile"
  grep -q "scripts/onboard.py rearm" "${DEST}/justfile"
  test -f "${DEST}/ONBOARDING.md"
  test -f "${DEST}/scripts/onboard.py"
  test -x "${DEST}/scripts/onboard.py"
  grep -q "<!-- POLYFORM_ONBOARDING_START -->" "${DEST}/AGENTS.md"
  grep -q "check-secrets:" "${DEST}/justfile"
  grep -q "check-secrets:" "${REPO_ROOT}/justfile"
  grep -q "protect-repo:" "${DEST}/justfile"
  grep -q "check-protection:" "${DEST}/justfile"
  grep -q "protect-repo:" "${REPO_ROOT}/justfile"
  grep -q "check-protection:" "${REPO_ROOT}/justfile"
  test -f "${DEST}/.github/rulesets/main-protection.json"
  test -f "${DEST}/scripts/protect_repo.py"
  test -x "${DEST}/scripts/protect_repo.py"
  python3 -c '
import json
with open("'"${DEST}"'/.github/rulesets/main-protection.json", "r") as f:
    data = json.load(f)
assert data["name"] == "main-protection", "Ruleset name mismatch"
assert data["enforcement"] == "active", "Ruleset must be active"
rule_types = {r["type"] for r in data.get("rules", [])}
assert "deletion" in rule_types, "Missing deletion rule"
assert "non_fast_forward" in rule_types, "Missing non_fast_forward rule"
assert "required_status_checks" in rule_types, "Missing required_status_checks rule"
assert "pull_request" in rule_types, "Missing pull_request rule"
'
  grep -q "https://github.com/gitleaks/gitleaks" "${DEST}/.pre-commit-config.yaml"
  grep -q "rev: v8.24.0" "${DEST}/.pre-commit-config.yaml"
  grep -q "secrets-scan:" "${DEST}/.github/workflows/ci.yml"
  grep -q "secrets-scan:" "${REPO_ROOT}/.github/workflows/ci.yml"
  grep -q 'GITLEAKS_VERSION="8.24.0"' "${DEST}/.github/workflows/ci.yml"
  grep -q "gitleaks detect --verbose" "${DEST}/.github/workflows/ci.yml"

  if [[ "${CI_GPU_RUNNER}" == "krun_apple_silicon" ]]; then
    test -f "${DEST}/.github/workflows/gpu-ci.yml"
    grep -q "runs-on: \[self-hosted, linux, arm64, gpu\]" "${DEST}/.github/workflows/gpu-ci.yml"
    grep -q "renderD128" "${DEST}/.github/workflows/gpu-ci.yml"
    grep -q "Experimental / WIP" "${DEST}/.github/workflows/gpu-ci.yml"
    grep -q "cancel-in-progress: true" "${DEST}/.github/workflows/gpu-ci.yml"
    grep -q "test-gpu:" "${DEST}/justfile"
    grep -q "gh-krun-runner" "${DEST}/NEXT_STEPS.md"
    grep -q "Experimental / WIP" "${DEST}/NEXT_STEPS.md"
    grep -q "must be booted" "${DEST}/NEXT_STEPS.md"
    grep -q "Ephemeral Apple Silicon GPU Runner Invariant" "${DEST}/AGENTS.md"
  else
    # Negative control: GPU CI workflow must not be generated when ci_gpu_runner is default (none)
    test ! -f "${DEST}/.github/workflows/gpu-ci.yml"
    if grep -q "test-gpu:" "${DEST}/justfile"; then
      echo "ERROR: ${FIXTURE} justfile must not contain test-gpu when ci_gpu_runner is not enabled" >&2
      exit 1
    fi
  fi
  grep -q "model: ~anthropic/claude-sonnet-latest" "${DEST}/.github/workflows/momus.yml"
  grep -q "base_url: https://openrouter.ai/api/v1" "${DEST}/.github/workflows/momus.yml"
  grep -q "only_collaborators: true" "${DEST}/.github/workflows/momus.yml"
  grep -q "environment: code-review" "${DEST}/.github/workflows/momus.yml"
  grep -q "LLM_API_KEY:" "${DEST}/.github/workflows/momus.yml"
  grep -q "permissions: {}" "${DEST}/.github/workflows/momus.yml"
  grep -q "github.event.sender.type != 'Bot'" "${DEST}/.github/workflows/momus.yml"
  grep -q "~anthropic/claude-sonnet-latest" "${DEST}/.momus.yaml"
  grep -q "https://openrouter.ai/api/v1" "${DEST}/.momus.yaml"
  grep -q "import? 'justfile.local'" "${DEST}/justfile"

  # Test local justfile extension hook
  echo "test-hook:" > "${DEST}/justfile.local"
  echo "    @echo 'local-hook-active'" >> "${DEST}/justfile.local"
  LOCAL_HOOK_OUT=$(cd "${DEST}" && just test-hook)
  rm -f "${DEST}/justfile.local"
  if [[ "${LOCAL_HOOK_OUT}" != "local-hook-active" ]]; then
    echo "ERROR: justfile.local extension hook failed to execute in ${FIXTURE}" >&2
    exit 1
  fi

  # Auto-tag workflow target checks
  test -f "${DEST}/.github/workflows/auto-tag.yml"
  if [[ "${HAS_NIM}" == "true" ]]; then
    grep -E -q '(\*\.nimble|'"${PKG_SLUG}"'\.nimble)' "${DEST}/.github/workflows/auto-tag.yml"
  elif [[ "${HAS_PYTHON}" == "true" ]]; then
    grep -q "pyproject.toml" "${DEST}/.github/workflows/auto-tag.yml"
  elif [[ "${HAS_TYPESCRIPT}" == "true" ]]; then
    grep -q "package.json" "${DEST}/.github/workflows/auto-tag.yml"
  fi

  echo ">>> [VERIFY] Negative controls & anti-green-mirage assertions..."
  # Strict negative control: pure python and pure typescript must have ZERO Nim artifacts
  if [[ "${HAS_NIM}" == "false" ]]; then
    test ! -f "${DEST}/${PKG_SLUG}.nimble"
    test ! -f "${DEST}/nim.cfg"
    test ! -f "${DEST}/config.nims"
    test ! -d "${DEST}/src"
    NIM_LEAK=$(find "${DEST}" -maxdepth 3 \( -name "*.nim" -o -name "*.nimble" \) | grep -v ".git" || true)
    if [[ -n "${NIM_LEAK}" ]]; then
      echo "ERROR: Found leaked Nim files in non-Nim fixture ${FIXTURE}:" >&2
      echo "${NIM_LEAK}" >&2
      exit 1
    fi
  else
    test -f "${DEST}/${PKG_SLUG}.nimble"
    test -f "${DEST}/nim.cfg"
    test -f "${DEST}/config.nims"
    grep -q "ffile-prefix-map" "${DEST}/config.nims"
    test -d "${DEST}/src"
    test -f "${DEST}/tests/test_${PKG_SLUG}.nim"
    grep -q "Nimony 3.0 Compatibility Check" "${DEST}/.github/workflows/ci.yml"
    grep -q "check-nimony:" "${DEST}/justfile"
    grep -q -- '--nimcache:"nimcache/\$projectName"' "${DEST}/nim.cfg"
    grep -q "testCacheRoot" "${DEST}/tests/config.nims"
    grep -q "clean-cache:" "${DEST}/justfile"
    grep -q "clean-cache:" "${REPO_ROOT}/justfile"
  fi

  # Negative control: non-python fixtures must not have Python artifacts
  if [[ "${HAS_PYTHON}" == "false" ]]; then
    test ! -f "${DEST}/pyproject.toml"
    test ! -d "${DEST}/src_py"
    test ! -d "${DEST}/tests_py"
  else
    test -f "${DEST}/pyproject.toml"
    test -d "${DEST}/src_py"
    test -d "${DEST}/tests_py"
    grep -q '"3.13t"' "${DEST}/.github/workflows/ci.yml"
    grep -q '"3.14t"' "${DEST}/.github/workflows/ci.yml"
    grep -q 'python -m pytest tests_py/' "${DEST}/.github/workflows/ci.yml"
    if [[ "${HAS_NIM}" == "true" ]]; then
      grep -q "CIBW_ENABLE: cpython-freethreaded" "${DEST}/.github/workflows/cibuildwheel.yml"
      grep -q "gNimMainState" "${DEST}/src/${PKG_SLUG}.nim"
      grep -q "nim_bridge_strategy" "${DEST}/src/${PKG_SLUG}.nim"
      grep -q 'BRIDGE_STRATEGY = "naganim"' "${DEST}/src_py/${PKG_SLUG}/__init__.py"
      grep -q "load_cffi_library" "${DEST}/src_py/${PKG_SLUG}/__init__.py"
    fi
  fi

  # Negative control: non-typescript fixtures must not have root TS package.json
  if [[ "${HAS_TYPESCRIPT}" == "false" ]]; then
    test ! -f "${DEST}/package.json"
    test ! -f "${DEST}/tsconfig.json"
    test ! -d "${DEST}/ts"
  else
    test -f "${DEST}/package.json"
    test -f "${DEST}/tsconfig.json"
    test -d "${DEST}/ts"
  fi

  # Negative control: non-C/C++ fixtures must not have include/ or build_c_archive.py
  if [[ "${HAS_C_CPP}" == "false" ]]; then
    test ! -d "${DEST}/include"
    test ! -f "${DEST}/headerkit.toml"
    test ! -f "${DEST}/scripts/build_c_archive.py"
    if grep -q "build-c-archive:" "${DEST}/justfile"; then
      echo "ERROR: ${FIXTURE} justfile must not contain build-c-archive when has_c_cpp=false" >&2
      exit 1
    fi
  else
    test -d "${DEST}/include"
    test -f "${DEST}/scripts/build_c_archive.py"
    test -x "${DEST}/scripts/build_c_archive.py"
    grep -q "build-c-archive:" "${DEST}/justfile"
    if [[ "${C_BINDING}" == "headerkit" ]]; then
      test -f "${DEST}/headerkit.toml"
      test -f "${DEST}/scripts/generate_bindings.py"
      test -f "${DEST}/tests/test_tripwire.nim"
      test -f "${DEST}/src/${PKG_SLUG}/bindings.nim"
      test -f "${DEST}/src/${PKG_SLUG}/dsl.nim"
      test -f "${DEST}/tests/test_dsl.nim"
      grep -q "out_path = bindings_dir / \"bindings.nim\"" "${DEST}/scripts/generate_bindings.py"
      grep -q "export bindings" "${DEST}/src/${PKG_SLUG}.nim"
      grep -q "export dsl" "${DEST}/src/${PKG_SLUG}.nim"
    fi
  fi

  # Embedded negative and positive controls
  if [[ "${HAS_EMBEDDED}" == "true" ]]; then
    grep -q "embedded = true" "${DEST}/headerkit.toml"
    test -f "${DEST}/embedded.cfg"
    grep -q -- "--os:standalone" "${DEST}/embedded.cfg"
    grep -q -- "--mm:arc" "${DEST}/embedded.cfg"
    test -f "${DEST}/CMakeLists.txt"
    grep -q "STATIC" "${DEST}/CMakeLists.txt"
  elif [[ "${HAS_NIM}" == "true" ]]; then
    test ! -f "${DEST}/embedded.cfg"
    grep -q -- "--mm:orc" "${DEST}/nim.cfg"
  fi

  # Negative control for Momus review exclusion
  if [[ "${FIXTURE}" == "fixture-pure-nim" ]]; then
    echo ">>> [VERIFY] Negative control: verifying momus exclusion when enable_momus_review=false..."
    MOMUS_NEG_DEST="${FIXTURE_DIR}/momus_neg_test"
    uvx copier copy --vcs-ref=HEAD --trust --defaults \
      -d project_name="Momus Neg Test" \
      -d repo_name="momus-neg-test" \
      -d package_name="momus_neg_test" \
      -d has_nim=true \
      -d has_python=false \
      -d has_typescript=false \
      -d has_c_cpp=false \
      -d docs_engine="none" \
      -d enable_momus_review=false \
      "${REPO_ROOT}" "${MOMUS_NEG_DEST}"
    test ! -f "${MOMUS_NEG_DEST}/.momus.yaml"
    test ! -f "${MOMUS_NEG_DEST}/.github/workflows/momus.yml"
    rm -rf "${MOMUS_NEG_DEST}"
    echo ">>> [VERIFY] Negative control passed: .momus.yaml and momus.yml successfully excluded."
  fi

  if [[ "${FIXTURE}" == "fixture-nim-py" ]]; then
    echo ">>> [VERIFY] Negative control: verifying nimony_ci=false and python_freethreaded_ci=false exclusions and ctypes_cabi bridge..."
    FT_NEG_DEST="${FIXTURE_DIR}/ft_nimony_neg_test"
    uvx copier copy --vcs-ref=HEAD --trust --defaults \
      -d project_name="FT Nimony Neg Test" \
      -d repo_name="ft-nimony-neg-test" \
      -d package_name="ft_nimony_neg_test" \
      -d has_nim=true \
      -d has_python=true \
      -d python_bridge_strategy="ctypes_cabi" \
      -d python_freethreaded_ci=false \
      -d nimony_ci=false \
      -d has_typescript=false \
      -d has_c_cpp=false \
      -d docs_engine="none" \
      -d enable_momus_review=false \
      "${REPO_ROOT}" "${FT_NEG_DEST}"
    if grep -q "Nimony 3.0 Compatibility Check" "${FT_NEG_DEST}/.github/workflows/ci.yml"; then
      echo "ERROR: nimony_ci=false still rendered Nimony 3.0 Compatibility Check in ci.yml" >&2
      exit 1
    fi
    if grep -q "check-nimony:" "${FT_NEG_DEST}/justfile"; then
      echo "ERROR: nimony_ci=false still rendered check-nimony in justfile" >&2
      exit 1
    fi
    if grep -q '"3.13t"' "${FT_NEG_DEST}/.github/workflows/ci.yml"; then
      echo "ERROR: python_freethreaded_ci=false still rendered 3.13t in ci.yml" >&2
      exit 1
    fi
    if grep -q "cpython-freethreaded" "${FT_NEG_DEST}/.github/workflows/cibuildwheel.yml"; then
      echo "ERROR: python_freethreaded_ci=false still rendered cpython-freethreaded in cibuildwheel.yml" >&2
      exit 1
    fi
    grep -q "bridge: \`ctypes_cabi\`" "${FT_NEG_DEST}/NEXT_STEPS.md"
    grep -q 'BRIDGE_STRATEGY = "ctypes_cabi"' "${FT_NEG_DEST}/src_py/ft_nimony_neg_test/__init__.py"
    if grep -q "nim_bridge_strategy" "${FT_NEG_DEST}/src/ft_nimony_neg_test.nim"; then
      echo "ERROR: ctypes_cabi rendered naganim-only nim_bridge_strategy in ft_nimony_neg_test.nim" >&2
      exit 1
    fi
    test -f "${FT_NEG_DEST}/CMakeLists.txt"
    uv run --with pyyaml python3 -c '
import glob, yaml
for wf in glob.glob("'"${FT_NEG_DEST}"'/.github/workflows/*.yml"):
    with open(wf, "r") as f:
        data = yaml.safe_load(f)
    assert isinstance(data, dict) and "jobs" in data, f"Invalid workflow YAML: {wf}"
'
    rm -rf "${FT_NEG_DEST}"
    echo ">>> [VERIFY] Negative control passed: nimony_ci=false, python_freethreaded_ci=false, and ctypes_cabi bridge verified."
  fi

  echo ">>> [VERIFY] Validating rendered GitHub Actions workflow YAML syntax for ${FIXTURE}..."
  uv run --with pyyaml python3 -c '
import glob, yaml
for wf in glob.glob("'"${DEST}"'/.github/workflows/*.yml"):
    with open(wf, "r") as f:
        data = yaml.safe_load(f)
    assert isinstance(data, dict) and "jobs" in data, f"Invalid workflow YAML: {wf}"
'

  echo ">>> [SETUP] Installing required toolchain dependencies for ${FIXTURE}..."
  if [[ "${HAS_TYPESCRIPT}" == "true" ]]; then
    (cd "${DEST}" && npm install --no-audit --no-fund)
  fi
  if [[ "${DOCS_ENGINE}" == "starlight" ]]; then
    (cd "${DEST}/docs" && npm install --no-audit --no-fund --legacy-peer-deps)
  fi

  # LINT VERIFICATION
  if [[ "${MODE}" == "all" || "${MODE}" == "lint" ]]; then
    echo ">>> [LINT] Running linters for ${FIXTURE}..."
    if [[ "${HAS_NIM}" == "true" ]]; then
      (cd "${DEST}" && nph --check .)
      (cd "${DEST}" && nimble check)
    fi
    if [[ "${HAS_TYPESCRIPT}" == "true" ]]; then
      (cd "${DEST}" && npx tsc --noEmit)
    fi
    if [[ "${HAS_PYTHON}" == "true" ]]; then
      (cd "${DEST}" && uv run --with ruff ruff check .)
    elif [[ "${HAS_C_CPP}" == "true" ]]; then
      (cd "${DEST}" && uv run --with ruff ruff check scripts/build_c_archive.py)
    fi
    echo ">>> [LINT] ${FIXTURE} linters passed cleanly."
  fi

  # TEST VERIFICATION
  if [[ "${MODE}" == "all" || "${MODE}" == "test" ]]; then
    echo ">>> [TEST] Running test suites for ${FIXTURE}..."
    if [[ "${HAS_NIM}" == "true" ]]; then
      (cd "${DEST}" && nimble test)
      (cd "${DEST}" && just check-nimony)

      echo ">>> [TEST] Verifying bounded per-suite test runner contract..."
      NIMBLE_FILE="${DEST}/${PKG_SLUG}.nimble"
      TIMEOUT_ENV="$(echo "${PKG_SLUG}" | tr '[:lower:]' '[:upper:]')_TEST_TIMEOUT"
      grep -q 'DefaultSuiteTimeoutSec = 300' "${NIMBLE_FILE}"
      grep -q -- '--kill-after=10' "${NIMBLE_FILE}"
      grep -q "TimeoutEnvVar = \"${TIMEOUT_ENV}\"" "${NIMBLE_FILE}"
      RAW_RUNS=$(grep -nE 'exec "nim (r |c .*-r )' "${NIMBLE_FILE}" | grep -v 'tools/docgen.nim' || true)
      if [[ -n "${RAW_RUNS}" ]]; then
        echo "ERROR: unbounded raw 'nim r' / 'nim c -r' test execution in ${NIMBLE_FILE}:" >&2
        echo "${RAW_RUNS}" >&2
        exit 1
      fi

FORCE_ENV="$(echo "${PKG_SLUG}" | tr '[:lower:]' '[:upper:]')_FORCE_PORTABLE_TIMEOUT"
      # Every control runs twice: with GNU timeout (when present) and with the
      # portable scripts/bounded_run.nim fallback forced (FORCE_PORTABLE=1).
      for FORCE_PORTABLE in 0 1; do
      if [[ "${FORCE_PORTABLE}" == "1" ]]; then
        rm -f "${DEST}/nimcache/tools/bounded_run" "${DEST}/nimcache/tools/bounded_run.exe"
        PORTABLE_OUT=$(cd "${DEST}" && env "${FORCE_ENV}=1" nimble test 2>&1) || {
          echo "ERROR: nimble test failed under ${FORCE_ENV}=1:" >&2
          echo "${PORTABLE_OUT}" >&2
          exit 1
        }
        if ! ls "${DEST}"/nimcache/tools/bounded_run* >/dev/null 2>&1; then
          echo "ERROR: ${FORCE_ENV}=1 did not build the portable runner (GNU timeout still used?)" >&2
          exit 1
        fi
        # Helper publication race: two separate checkouts (own nimcache/bin, so
        # their suite binaries cannot collide) share ONE nimcache/tools via
        # symlink and rebuild/publish the helper at the same time; both must pass
        # and no temp helper may be left behind.
        PF_COPY="${FIXTURE_DIR}/${FIXTURE}-race"
        rm -rf "${PF_COPY}"
        cp -R "${DEST}" "${PF_COPY}"
        mkdir -p "${DEST}/nimcache/tools"
        rm -rf "${PF_COPY}/nimcache/tools"
        ln -s "${DEST}/nimcache/tools" "${PF_COPY}/nimcache/tools"
        (cd "${DEST}" && env "${FORCE_ENV}=1" nimble test >"${FIXTURE_DIR}/pf-a.log" 2>&1) &
        PF_A=$!
        (cd "${PF_COPY}" && env "${FORCE_ENV}=1" nimble test >"${FIXTURE_DIR}/pf-b.log" 2>&1) &
        PF_B=$!
        PF_RC=0
        wait "${PF_A}" || PF_RC=1
        wait "${PF_B}" || PF_RC=1
        if [[ "${PF_RC}" -ne 0 ]]; then
          echo "ERROR: racing forced-portable nimble test runs failed:" >&2
          cat "${FIXTURE_DIR}/pf-a.log" "${FIXTURE_DIR}/pf-b.log" >&2
          exit 1
        fi
        rm -rf "${PF_COPY}" "${FIXTURE_DIR}/pf-a.log" "${FIXTURE_DIR}/pf-b.log"
        for BAD_SECS in abc 0 -5; do
          set +e
          BAD_HELPER_OUT=$("${DEST}"/nimcache/tools/bounded_run* "${BAD_SECS}" x true 2>&1)
          BAD_HELPER_RC=$?
          set -e
          if [[ "${BAD_HELPER_RC}" -ne 2 ]] || ! grep -q "must be a positive integer" <<< "${BAD_HELPER_OUT}"; then
            echo "ERROR: bounded_run accepted <secs>='${BAD_SECS}' (rc=${BAD_HELPER_RC}): ${BAD_HELPER_OUT}" >&2
            exit 1
          fi
        done
        PF_STRAY=$(find "${DEST}/nimcache/tools" -type f ! -name 'bounded_run' ! -name 'bounded_run.exe' 2>/dev/null || true)
        if [[ -n "${PF_STRAY}" ]]; then
          echo "ERROR: stray files in nimcache/tools after concurrent runs:" >&2
          echo "${PF_STRAY}" >&2
          exit 1
        fi
      fi
      # Negative control 1: a hanging suite must be killed and reported, not stall.
      # It also reads stdin, which must be the null device (EOF, never a TTY block).
      HANG_SUITE="${DEST}/tests/test_zz_hang.nim"
      printf 'import std/os\ndiscard stdin.readAll()\nwhile true:\n  sleep(100)\n' > "${HANG_SUITE}"
      HANG_START=$(date +%s)
      set +e
      HANG_OUT=$(cd "${DEST}" && env "${FORCE_ENV}=${FORCE_PORTABLE}" "${TIMEOUT_ENV}=3" nimble test 2>&1)
      HANG_RC=$?
      set -e
      HANG_ELAPSED=$(( $(date +%s) - HANG_START ))
      rm -f "${HANG_SUITE}"
      if [[ "${HANG_RC}" -eq 0 ]]; then
        echo "ERROR: nimble test passed despite a hanging suite (timeout not enforced)" >&2
        exit 1
      fi
      if ! grep -qx "TIMEOUT: tests/test_zz_hang.nim exceeded 3s" <<< "${HANG_OUT}"; then
        echo "ERROR: expected a standalone 'TIMEOUT: tests/test_zz_hang.nim exceeded 3s' line in output:" >&2
        echo "${HANG_OUT}" >&2
        exit 1
      fi
      # Bound: compile time for all suites + 3s budget; must be far below unbounded.
      if [[ "${HANG_ELAPSED}" -gt 120 ]]; then
        echo "ERROR: hanging suite took ${HANG_ELAPSED}s; timeout bound ineffective" >&2
        exit 1
      fi

      # Negative control 2: an ordinarily failing suite fails the task WITHOUT a
      # TIMEOUT report, and the failure text never carries the marker. Uses the
      # bare 't' prefix to prove tests/t*.nim modules are discovered.
      FAIL_SUITE="${DEST}/tests/tzz_fail.nim"
      printf 'quit(1)\n' > "${FAIL_SUITE}"
      set +e
      FAIL_OUT=$(cd "${DEST}" && env "${FORCE_ENV}=${FORCE_PORTABLE}" "${TIMEOUT_ENV}=3" nimble test 2>&1)
      FAIL_RC=$?
      set -e
      rm -f "${FAIL_SUITE}"
      if [[ "${FAIL_RC}" -eq 0 ]]; then
        echo "ERROR: nimble test passed despite failing tests/tzz_fail.nim (t*.nim not discovered?)" >&2
        exit 1
      fi
      if grep -q "TIMEOUT:" <<< "${FAIL_OUT}"; then
        echo "ERROR: ordinary suite failure was reported with TIMEOUT text:" >&2
        echo "${FAIL_OUT}" >&2
        exit 1
      fi

      # Compiled suite binaries are removed after pass, fail, and timeout alike.
      LEFTOVER_BINS=$(find "${DEST}/nimcache/bin" -type f 2>/dev/null || true)
      if [[ -n "${LEFTOVER_BINS}" ]]; then
        echo "ERROR: compiled suite binaries left in nimcache/bin:" >&2
        echo "${LEFTOVER_BINS}" >&2
        exit 1
      fi

      # Negative control 3: a malformed override is rejected, never silently ignored.
      set +e
      BAD_OUT=$(cd "${DEST}" && env "${FORCE_ENV}=${FORCE_PORTABLE}" "${TIMEOUT_ENV}=abc" nimble test 2>&1)
      BAD_RC=$?
      set -e
      if [[ "${BAD_RC}" -eq 0 ]] || ! grep -q "ERROR: ${TIMEOUT_ENV}='abc' is not an integer" <<< "${BAD_OUT}"; then
        echo "ERROR: malformed ${TIMEOUT_ENV} was not rejected (rc=${BAD_RC}):" >&2
        echo "${BAD_OUT}" >&2
        exit 1
      fi
      echo ">>> [TEST] Bounded test runner enforced timeout (${HANG_ELAPSED}s) and rejected bad override (force-portable=${FORCE_PORTABLE})."
      done

      echo ">>> [TEST] Verifying nimble testFast / just test-fast bundling & timeout contract..."
      assert_no_megatest() {
        if [[ -f "${DEST}/nimcache/megatest.nim" ]]; then
          echo "ERROR: nimcache/megatest.nim driver left behind $1:" >&2
          ls -la "${DEST}/nimcache" >&2
          exit 1
        fi
      }
      if ! grep -q "test-fast:" "${DEST}/justfile"; then
        echo "ERROR: ${FIXTURE} justfile has no test-fast recipe" >&2
        exit 1
      fi
      if ! (cd "${DEST}" && just test-fast); then
        echo "ERROR: just test-fast failed on the stock fixture" >&2
        exit 1
      fi
      assert_no_megatest "after just test-fast"
      LEFTOVER_FAST_BINS=$(find "${DEST}/nimcache/bin" -type f 2>/dev/null || true)
      if [[ -n "${LEFTOVER_FAST_BINS}" ]]; then
        echo "ERROR: compiled binaries left in nimcache/bin after just test-fast:" >&2
        echo "${LEFTOVER_FAST_BINS}" >&2
        exit 1
      fi

      mkdir -p "${DEST}/tests/unit"
      printf 'import std/unittest\nsuite "unit sample":\n  test "passes":\n    check true\n' > "${DEST}/tests/unit/test_unit_sample.nim"
      if ! (cd "${DEST}" && just test-fast); then
        echo "ERROR: just test-fast failed with tests/unit/test_unit_sample.nim" >&2
        exit 1
      fi
      assert_no_megatest "after just test-fast with tests/unit"

      printf 'import std/os\ndiscard stdin.readAll()\nwhile true:\n  sleep(100)\n' > "${DEST}/tests/unit/test_zz_hang.nim"
      set +e
      FAST_HANG_OUT=$(cd "${DEST}" && env "${FORCE_ENV}=${FORCE_PORTABLE}" "${TIMEOUT_ENV}=3" nimble testFast 2>&1)
      FAST_HANG_RC=$?
      set -e
      rm -rf "${DEST}/tests/unit"
      if [[ "${FAST_HANG_RC}" -eq 0 ]]; then
        echo "ERROR: nimble testFast passed despite hanging tests/unit/test_zz_hang.nim" >&2
        exit 1
      fi
      if ! grep -q "^TIMEOUT: .*exceeded 3s$" <<< "${FAST_HANG_OUT}"; then
        echo "ERROR: expected 'TIMEOUT: ... exceeded 3s' line from nimble testFast:" >&2
        echo "${FAST_HANG_OUT}" >&2
        exit 1
      fi
      assert_no_megatest "after nimble testFast timeout (rc=${FAST_HANG_RC}); output was:
${FAST_HANG_OUT}"
      LEFTOVER_FAST_BINS=$(find "${DEST}/nimcache/bin" -type f 2>/dev/null || true)
      if [[ -n "${LEFTOVER_FAST_BINS}" ]]; then
        echo "ERROR: compiled binaries left in nimcache/bin after nimble testFast timeout:" >&2
        echo "${LEFTOVER_FAST_BINS}" >&2
        exit 1
      fi
      # Same contract under the forced portable runner.
      mkdir -p "${DEST}/tests/unit"
      printf 'import std/unittest\nsuite "unit sample":\n  test "passes":\n    check true\n' > "${DEST}/tests/unit/test_unit_sample.nim"
      if ! (cd "${DEST}" && env "${FORCE_ENV}=1" nimble testFast); then
        echo "ERROR: nimble testFast failed under ${FORCE_ENV}=1" >&2
        exit 1
      fi
      printf 'import std/os\ndiscard stdin.readAll()\nwhile true:\n  sleep(100)\n' > "${DEST}/tests/unit/test_zz_hang.nim"
      set +e
      PFAST_OUT=$(cd "${DEST}" && env "${FORCE_ENV}=1" "${TIMEOUT_ENV}=3" nimble testFast 2>&1)
      PFAST_RC=$?
      set -e
      rm -rf "${DEST}/tests/unit"
      if [[ "${PFAST_RC}" -eq 0 ]] || ! grep -q "^TIMEOUT: .*exceeded 3s$" <<< "${PFAST_OUT}"; then
        echo "ERROR: forced-portable nimble testFast did not time out with a TIMEOUT line (rc=${PFAST_RC}):" >&2
        echo "${PFAST_OUT}" >&2
        exit 1
      fi
      assert_no_megatest "after forced-portable nimble testFast timeout"
      PFAST_BINS=$(find "${DEST}/nimcache/bin" -type f 2>/dev/null || true)
      if [[ -n "${PFAST_BINS}" ]]; then
        echo "ERROR: compiled binaries left in nimcache/bin after forced-portable testFast:" >&2
        echo "${PFAST_BINS}" >&2
        exit 1
      fi
      echo ">>> [TEST] nimble testFast verified (bundling, tests/unit/ discovery, and timeout)."
    fi
    if [[ "${HAS_TYPESCRIPT}" == "true" && "${TS_BRIDGE}" == "wasm" ]]; then
      echo ">>> [BUILD] Compiling WASM module..."
      (cd "${DEST}" && bash scripts/compile_wasm.sh)
      must test -f "${DEST}/dist/${PKG_SLUG}.wasm"
      (cd "${DEST}" && npx vitest run)
    elif [[ "${HAS_TYPESCRIPT}" == "true" ]]; then
      (cd "${DEST}" && npx vitest run)
    fi
    if [[ "${HAS_PYTHON}" == "true" ]]; then
      (cd "${DEST}" && uv run --with pytest pytest tests_py/)
    fi
    if [[ "${HAS_C_CPP}" == "true" && "${C_BINDING}" == "headerkit" ]]; then
      echo ">>> [TEST] Verifying C ABI & HeaderKit tripwire..."
      # Tripwire test runs as part of nimble test in tests/test_tripwire.nim
      must test -f "${DEST}/tests/test_tripwire.nim"
    fi
    if [[ "${HAS_C_CPP}" == "true" ]]; then
      echo ">>> [TEST] Verifying content-addressed static C archive cache across directory depths..."
      ARC_DIR_A="${FIXTURE_DIR}/arc-a/${FIXTURE}"
      ARC_DIR_B="${FIXTURE_DIR}/nested/arc-b/${FIXTURE}"
      ARCHIVE_CACHE="${FIXTURE_DIR}/c-archive-cache"
      uvx copier copy "${COPIER_ARGS[@]}" "${REPO_ROOT}" "${ARC_DIR_A}"
      uvx copier copy "${COPIER_ARGS[@]}" "${REPO_ROOT}" "${ARC_DIR_B}"

      A1=$(cd "${ARC_DIR_A}" && POLYFORM_C_ARCHIVE_CACHE="${ARCHIVE_CACHE}" just build-c-archive)
      must test -s "${A1}"
      STAT_A1=$(stat -c "%i %Y" "${A1}" 2>/dev/null || stat -f "%i %m" "${A1}")

      A2=$(cd "${ARC_DIR_B}" && POLYFORM_C_ARCHIVE_CACHE="${ARCHIVE_CACHE}" just build-c-archive)
      if [[ "${A2}" != "${A1}" ]]; then
        echo "ERROR: cross-directory C archive cache miss: A1=${A1}, A2=${A2}" >&2
        exit 1
      fi
      STAT_A2=$(stat -c "%i %Y" "${A2}" 2>/dev/null || stat -f "%i %m" "${A2}")
      if [[ "${STAT_A2}" != "${STAT_A1}" ]]; then
        echo "ERROR: C archive was rewritten instead of cache hit: ${STAT_A1} vs ${STAT_A2}" >&2
        exit 1
      fi

      printf '\n/* cache-invalidation-probe */\n' >> "${ARC_DIR_B}/include/${PKG_SLUG}.h"
      A3=$(cd "${ARC_DIR_B}" && POLYFORM_C_ARCHIVE_CACHE="${ARCHIVE_CACHE}" just build-c-archive)
      if [[ "${A3}" == "${A1}" ]] || [[ ! -s "${A3}" ]]; then
        echo "ERROR: header change did not invalidate C archive cache: A1=${A1}, A3=${A3}" >&2
        exit 1
      fi

      set +e
      EMPTY_ARC_OUT=$(cd "${ARC_DIR_B}" && python3 scripts/build_c_archive.py --name empty --sources "include/nonexistent_*.c" 2>&1)
      EMPTY_ARC_RC=$?
      set -e
      if [[ "${EMPTY_ARC_RC}" -eq 0 ]]; then
        echo "ERROR: build_c_archive.py exited 0 despite missing sources" >&2
        echo "${EMPTY_ARC_OUT}" >&2
        exit 1
      fi
      rm -rf "${FIXTURE_DIR}/arc-a" "${FIXTURE_DIR}/nested" "${ARCHIVE_CACHE}"
      echo ">>> [TEST] C archive cache hit, header invalidation, and missing-source negative control passed."
    fi
    if [[ "${DOCS_ENGINE}" == "starlight" ]]; then
      echo ">>> [TEST] Verifying documentation build for ${FIXTURE} (starlight)..."
      (cd "${DEST}" && just docs-build)
      must test -d "${DEST}/docs/dist"
      must test -f "${DEST}/docs/dist/index.html"
      echo ">>> [TEST] Documentation build passed and generated docs/dist."
    fi

    if [[ "${FIXTURE}" == "fixture-pure-nim" ]]; then
      echo ">>> [TEST] Verifying active onboarding protocol lifecycle & self-destruction..."
      # 1. Run finish-onboarding to test self-destruction and git trailer stamping
      (cd "${DEST}" && just finish-onboarding)
      must test ! -f "${DEST}/ONBOARDING.md"
      if grep -q "<!-- POLYFORM_ONBOARDING_START -->" "${DEST}/AGENTS.md"; then
        echo "ERROR: AGENTS.md banner was not stripped by finish-onboarding" >&2
        exit 1
      fi
      TRAILER_VAL=$(cd "${DEST}" && git log -1 --grep="Polyform-Template-Ref:" --format="%(trailers:key=Polyform-Template-Ref,valueonly)")
      if [[ -z "${TRAILER_VAL}" ]]; then
        echo "ERROR: Polyform-Template-Ref trailer was not recorded by finish-onboarding" >&2
        exit 1
      fi

      # 2. Test upgrade re-arming with rich playbook generation
      (cd "${DEST}" && python3 scripts/onboard.py rearm --from v0.6.0 --to v0.7.0)
      must test -f "${DEST}/ONBOARDING.md"
      must grep -q "<!-- POLYFORM_ONBOARDING_START -->" "${DEST}/AGENTS.md"
      must grep -q "v0.6.0 -> v0.7.0" "${DEST}/ONBOARDING.md"
      must grep -q "Copier Working Tree Delta & Status" "${DEST}/ONBOARDING.md"
      must grep -q "Apple Silicon GPU Runner" "${DEST}/ONBOARDING.md"

      # 3. Test --no-commit flag (with --skip-watch-check verified against a stub gh)
      GH_STUB_DIR="${FIXTURE_DIR}/gh-stub-bin"
      GH_STUB_LOG="${FIXTURE_DIR}/gh-stub.log"
      mkdir -p "${GH_STUB_DIR}"
      cat <<'EOF' > "${GH_STUB_DIR}/gh"
#!/usr/bin/env python3
import json, os, sys

args = sys.argv[1:]
log_path = os.environ.get("GH_STUB_LOG")
if log_path:
    with open(log_path, "a", encoding="utf-8") as f:
        f.write(json.dumps(args) + "\n")

mode = os.environ.get("GH_STUB_MODE", "offline")
repo = "acme/404" if mode == "get_500_repo_404" else "acme/demo"

if args == ["repo", "view", "--json", "nameWithOwner", "-q", ".nameWithOwner"]:
    if mode == "offline":
        print("no git remotes found", file=sys.stderr)
        sys.exit(1)
    print(repo)
    sys.exit(0)

if args[:1] == ["api"]:
    is_put = "-X" in args and "PUT" in args
    if not is_put:
        if args != ["api", "-i", f"repos/{repo}/subscription"]:
            print(f"unexpected GET args: {args}", file=sys.stderr)
            sys.exit(2)
        if mode == "already_subscribed":
            sys.stdout.write(
                "HTTP/2.0 200 OK\r\nContent-Type: application/json\r\n\r\n"
                + json.dumps({"subscribed": True, "ignored": False})
                + "\n"
            )
            sys.exit(0)
        if mode == "unsubscribed_200":
            sys.stdout.write(
                "HTTP/2.0 200 OK\r\nContent-Type: application/json\r\n\r\n"
                + json.dumps({"subscribed": False, "ignored": False})
                + "\n"
            )
            sys.exit(0)
        if mode == "ignored":
            sys.stdout.write(
                "HTTP/2.0 200 OK\r\nContent-Type: application/json\r\n\r\n"
                + json.dumps({"subscribed": False, "ignored": True})
                + "\n"
            )
            sys.exit(0)
        if mode in ("not_subscribed", "put_fail"):
            sys.stdout.write(
                "HTTP/2.0 404 Not Found\r\nContent-Type: application/json\r\n\r\n"
                + json.dumps({"message": "Not Found", "status": "404"})
                + "\n"
            )
            print("gh: Not Found (HTTP 404)", file=sys.stderr)
            sys.exit(1)
        if mode == "get_500_repo_404":
            sys.stdout.write(
                "HTTP/2.0 500 Internal Server Error\r\nContent-Type: application/json\r\n\r\n"
                + json.dumps({"message": "Internal Server Error for acme/404"})
                + "\n"
            )
            print("gh: Internal Server Error (HTTP 500) for acme/404", file=sys.stderr)
            sys.exit(1)
    else:
        if "-f" in args:
            print("gh: Unprocessable Entity (HTTP 422): subscribed must be boolean (use -F, not -f)", file=sys.stderr)
            sys.exit(1)
        if args != ["api", "-X", "PUT", f"repos/{repo}/subscription", "-F", "subscribed=true"]:
            print(f"unexpected PUT args: {args}", file=sys.stderr)
            sys.exit(2)
        if mode in ("not_subscribed", "unsubscribed_200"):
            print(json.dumps({"subscribed": True, "ignored": False}))
            sys.exit(0)
        if mode == "put_fail":
            print("gh: Resource not accessible by integration (HTTP 403)", file=sys.stderr)
            sys.exit(1)

print(f"unexpected gh stub invocation: {args}", file=sys.stderr)
sys.exit(2)
EOF
      chmod +x "${GH_STUB_DIR}/gh"

      : > "${GH_STUB_LOG}"
      PREV_HEAD=$(cd "${DEST}" && git rev-parse HEAD)
      (cd "${DEST}" && PATH="${GH_STUB_DIR}:${PATH}" GH_STUB_LOG="${GH_STUB_LOG}" GH_STUB_MODE="not_subscribed" just finish-onboarding --no-commit --skip-watch-check)
      must test ! -f "${DEST}/ONBOARDING.md"
      if grep -q "<!-- POLYFORM_ONBOARDING_START -->" "${DEST}/AGENTS.md"; then
        echo "ERROR: AGENTS.md banner was not stripped by finish-onboarding --no-commit --skip-watch-check" >&2
        exit 1
      fi
      if [[ -s "${GH_STUB_LOG}" ]]; then
        echo "ERROR: --skip-watch-check still invoked gh: $(cat "${GH_STUB_LOG}")" >&2
        exit 1
      fi
      CURR_HEAD=$(cd "${DEST}" && git rev-parse HEAD)
      if [[ "${PREV_HEAD}" != "${CURR_HEAD}" ]]; then
        echo "ERROR: finish-onboarding --no-commit created an unexpected commit" >&2
        exit 1
      fi

      # 3b. Deterministic hermetic verification of ensure_github_watch across all 8 cases
      python3 -c '
import contextlib, importlib.util, io, json, os, tempfile

spec = importlib.util.spec_from_file_location("onboard", "'"${DEST}"'/scripts/onboard.py")
onboard = importlib.util.module_from_spec(spec)
spec.loader.exec_module(onboard)

stub_dir = "'"${GH_STUB_DIR}"'"
log_path = "'"${GH_STUB_LOG}"'"
repo_root = "'"${DEST}"'"
orig_path = os.environ.get("PATH", "")

expected_view = ["repo", "view", "--json", "nameWithOwner", "-q", ".nameWithOwner"]
expected_get = ["api", "-i", "repos/acme/demo/subscription"]
expected_put = ["api", "-X", "PUT", "repos/acme/demo/subscription", "-F", "subscribed=true"]

def run_case(mode, *, path_override=None):
    if os.path.exists(log_path):
        os.remove(log_path)
    os.environ["PATH"] = path_override if path_override is not None else (stub_dir + os.pathsep + orig_path)
    os.environ["GH_STUB_LOG"] = log_path
    os.environ["GH_STUB_MODE"] = mode
    out, err = io.StringIO(), io.StringIO()
    try:
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            res = onboard.ensure_github_watch(repo_root)
    finally:
        os.environ["PATH"] = orig_path
    calls = []
    if os.path.exists(log_path):
        with open(log_path, "r", encoding="utf-8") as f:
            calls = [json.loads(line) for line in f if line.strip()]
    return res, calls, out.getvalue(), err.getvalue()

# 1. Already subscribed -> exact GET only, no PUT
res, calls, out, err = run_case("already_subscribed")
assert res == "already_subscribed", f"expected already_subscribed, got {res}"
assert calls == [expected_view, expected_get], f"unexpected calls: {calls}"

# 2. Not subscribed (HTTP 404) -> invokes PUT with -F subscribed=true
res, calls, out, err = run_case("not_subscribed")
assert res == "subscribed", f"expected subscribed, got {res}"
assert calls == [expected_view, expected_get, expected_put], f"unexpected calls: {calls}"

# 3. HTTP 200 with subscribed=false, ignored=false -> invokes PUT with -F subscribed=true
res, calls, out, err = run_case("unsubscribed_200")
assert res == "subscribed", f"expected subscribed, got {res}"
assert calls == [expected_view, expected_get, expected_put], f"unexpected calls: {calls}"

# 4. Explicitly ignored -> respects setting, exact GET only, no PUT
res, calls, out, err = run_case("ignored")
assert res == "ignored", f"expected ignored, got {res}"
assert calls == [expected_view, expected_get], f"unexpected calls: {calls}"

# 5. Offline / no remote -> skipped, exact repo view only
res, calls, out, err = run_case("offline")
assert res == "skipped", f"expected skipped, got {res}"
assert calls == [expected_view], f"unexpected calls: {calls}"

# 6. gh absent from PATH -> skipped, zero invocations
with tempfile.TemporaryDirectory() as empty_bin:
    res, calls, out, err = run_case("not_subscribed", path_override=empty_bin)
assert res == "skipped", f"expected skipped when gh missing, got {res}"
assert calls == [], f"unexpected calls when gh missing: {calls}"

# 7. Negative control: PUT failure (HTTP 403) -> warn, non-fatal
res, calls, out, err = run_case("put_fail")
assert res == "warn", f"expected warn on PUT failure, got {res}"
assert calls == [expected_view, expected_get, expected_put], f"unexpected calls: {calls}"
assert "[WARN]" in err, f"expected [WARN] on stderr, got: {err!r}"
assert "-F subscribed=true" in err, f"expected -F hint on stderr, got: {err!r}"

# 8. Negative control: non-404 GET failure (HTTP 500) on repo named acme/404 -> warn, zero PUT calls
res, calls, out, err = run_case("get_500_repo_404")
assert res == "warn", f"expected warn on HTTP 500 GET failure, got {res}"
assert calls == [expected_view, ["api", "-i", "repos/acme/404/subscription"]], f"unexpected calls: {calls}"
assert "[WARN]" in err, f"expected [WARN] on stderr, got: {err!r}"

print("ensure_github_watch hermetic test matrix (8 cases) passed cleanly.")
'

      # 4. Simulate a real upgrade delta in .copier-answers.yml and re-arm
      (cd "${DEST}" && sed -i '' -e 's/^_commit:.*/_commit: v0.7.0/' .copier-answers.yml 2>/dev/null || sed -i -e 's/^_commit:.*/_commit: v0.7.0/' .copier-answers.yml)
      (cd "${DEST}" && python3 scripts/onboard.py rearm --from v0.6.0 --to v0.7.0)
      must test -f "${DEST}/ONBOARDING.md"
      must grep -q "<!-- POLYFORM_ONBOARDING_START -->" "${DEST}/AGENTS.md"

      # 5. Complete upgrade onboarding under simulated PUT failure (non-fatal) and assert upgrade commit message + trailer
      (cd "${DEST}" && PATH="${GH_STUB_DIR}:${PATH}" GH_STUB_LOG="${GH_STUB_LOG}" GH_STUB_MODE="put_fail" just finish-onboarding)
      rm -rf "${GH_STUB_DIR}" "${GH_STUB_LOG}"
      must test ! -f "${DEST}/ONBOARDING.md"
      if grep -q "<!-- POLYFORM_ONBOARDING_START -->" "${DEST}/AGENTS.md"; then
        echo "ERROR: AGENTS.md banner was not stripped on final finish-onboarding" >&2
        exit 1
      fi
      UPGRADE_COMMIT_MSG=$(cd "${DEST}" && git log -1 --pretty=%B)
      if [[ "${UPGRADE_COMMIT_MSG}" != *"upgrade template from"* ]]; then
        echo "ERROR: Expected upgrade commit message, got: ${UPGRADE_COMMIT_MSG}" >&2
        exit 1
      fi
      FINAL_TRAILER=$(cd "${DEST}" && git log -1 --grep="Polyform-Template-Ref:" --format="%(trailers:key=Polyform-Template-Ref,valueonly)")
      if [[ "${FINAL_TRAILER}" != "v0.7.0" ]]; then
        echo "ERROR: Expected Polyform-Template-Ref v0.7.0, got: ${FINAL_TRAILER}" >&2
        exit 1
      fi
      echo ">>> [TEST] Active onboarding lifecycle verified cleanly (bootstrap -> trailer -> rearm -> no-commit -> simulated upgrade -> upgrade commit)."
    fi

    # Canonical command surface check: 'just test' must pass cleanly
    echo ">>> [TEST] Verifying canonical command surface 'just test'..."
    (cd "${DEST}" && just test)

    if [[ "${HAS_NIM}" == "true" ]]; then
      # Anti-carcass assertion: zero stray compiled test binaries left in tests/
      STRAY_BINARIES=$(find "${DEST}/tests" -maxdepth 1 -type f -perm -u+x ! -name "*.*" 2>/dev/null || true)
      if [[ -n "${STRAY_BINARIES}" ]]; then
        echo "ERROR: Found stray compiled test binaries in ${DEST}/tests:" >&2
        echo "${STRAY_BINARIES}" >&2
        exit 1
      fi
      # Verify clean-cache recipe works
      (cd "${DEST}" && just clean-cache)
      must test ! -d "${DEST}/nimcache"
    fi

    if [[ ("${FIXTURE}" == "fixture-pure-nim" || "${FIXTURE}" == "fixture-nim-c") ]] && command -v ccache >/dev/null 2>&1; then
      echo ">>> [TEST] Verifying cross-directory ccache reuse & CCACHE_DISABLE=1 negative control for ${FIXTURE}..."
      CC_DIR_A="${FIXTURE_DIR}/ccache-a/${FIXTURE}"
      CC_DIR_B="${FIXTURE_DIR}/deep/ccache-b/${FIXTURE}"
      CC_STORE="${FIXTURE_DIR}/ccache-store-${FIXTURE}"
      mkdir -p "${CC_STORE}"
      uvx copier copy "${COPIER_ARGS[@]}" "${REPO_ROOT}" "${CC_DIR_A}"
      init_fixture_git "${CC_DIR_A}"
      uvx copier copy "${COPIER_ARGS[@]}" "${REPO_ROOT}" "${CC_DIR_B}"
      init_fixture_git "${CC_DIR_B}"

      CCACHE_DIR="${CC_STORE}" ccache -z >/dev/null
      (
        cd "${CC_DIR_A}"
        env -u CCACHE_BASEDIR -u CCACHE_NOHASHDIR -u CCACHE_SLOPPINESS -u CCACHE_DISABLE -u POLYFORM_NO_CCACHE \
          CCACHE_DIR="${CC_STORE}" nimble test
      )
      STATS_A="$(CCACHE_DIR="${CC_STORE}" ccache --print-stats)"
      MISSES_A="$(awk '/^cache_miss\t/ { print $2 + 0 }' <<< "${STATS_A}")"
      HITS_A="$(awk '/^(direct_cache_hit|preprocessed_cache_hit|cache_hit_direct|cache_hit_preprocessed)\t/ { sum += $2 } END { print sum + 0 }' <<< "${STATS_A}")"
      if [[ "${MISSES_A}" -le 0 ]]; then
        echo "ERROR: expected ccache misses > 0 after cold build in ${CC_DIR_A}, got ${MISSES_A}" >&2
        echo "${STATS_A}" >&2
        exit 1
      fi

      (
        cd "${CC_DIR_B}"
        env -u CCACHE_BASEDIR -u CCACHE_NOHASHDIR -u CCACHE_SLOPPINESS -u CCACHE_DISABLE -u POLYFORM_NO_CCACHE \
          CCACHE_DIR="${CC_STORE}" nimble test
      )
      STATS_B="$(CCACHE_DIR="${CC_STORE}" ccache --print-stats)"
      HITS_B="$(awk '/^(direct_cache_hit|preprocessed_cache_hit|cache_hit_direct|cache_hit_preprocessed)\t/ { sum += $2 } END { print sum + 0 }' <<< "${STATS_B}")"
      echo ">>> [TEST] ${FIXTURE} cross-directory ccache stats: misses_A=${MISSES_A}, hits_A=${HITS_A}, hits_B=${HITS_B}"
      if [[ "${HITS_B}" -le "${HITS_A}" ]]; then
        echo "ERROR: cross-directory ccache hits did not increase (hits_A=${HITS_A}, hits_B=${HITS_B})" >&2
        echo "${STATS_B}" >&2
        exit 1
      fi

      # Negative control: CCACHE_DISABLE=1 compiles and passes cleanly without ccache
      (
        cd "${CC_DIR_B}"
        just clean-cache
        env -u CCACHE_BASEDIR -u CCACHE_NOHASHDIR -u CCACHE_SLOPPINESS -u POLYFORM_NO_CCACHE \
          CCACHE_DISABLE=1 nimble test
      )
      rm -rf "${FIXTURE_DIR}/ccache-a" "${FIXTURE_DIR}/deep" "${CC_STORE}"
    fi

    echo ">>> [TEST] ${FIXTURE} test suites passed 100% green."
  fi

  echo ">>> [SUCCESS] Fixture ${FIXTURE} passed all matrix gates!"
done

echo ""
echo "======================================================================"
echo "=== [POLYFORM HARNESS] ALL COMPOSABLE FIXTURES PASSED VERIFICATION ==="
echo "======================================================================"

# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.10.0] - 2026-12-30

### Added
- **GitHub Notification Watch Check in Onboarding (`scripts/onboard.py`):** `just finish-onboarding` now checks the repository's GitHub notification subscription via `gh` and automatically subscribes the operator (`gh api -X PUT repos/{owner}/{repo}/subscription -F subscribed=true`) when not yet watching, respecting explicit `ignored` settings, skipping cleanly when offline/unauthenticated or without a GitHub remote, warning without failing on transient API errors, and supporting `--skip-watch-check` to opt out.

## [0.9.0] - 2026-12-13

### Changed
- **Renovate-Only Dependency Automation & Nimble Support:** Standardized root and downstream templates on Renovate-only version updates (centralized in `elijahr/renovate`, with GitHub native Dependabot security alerts remaining enabled at the repository level). Set top-level `"rangeStrategy": "update-lockfile"` across `.github/renovate.json` and `template/.github/renovate.json.jinja`, added `**/*.nimble` (`rangeStrategy: "update-lockfile"`, grouped into `nimble dependencies`) plus GitHub Actions and dev-dependency grouping rules, and removed the top-level `"nimble"` ban from verifier checks while keeping upstream `renovate-config-validator` 100% green.
- Renamed `.github/workflows/dependabot-verify.yml` and `template/.github/workflows/dependabot-verify.yml.jinja` to `.github/workflows/renovate-verify.yml` and `template/.github/workflows/renovate-verify.yml.jinja`, asserting `.github/dependabot.yml` absence alongside Python + `renovate-config-validator` checks.

### Fixed
- Trimmed trailing whitespace in `template/NEXT_STEPS.md.jinja` and `template/ONBOARDING.md.jinja` so downstream `pre-commit` `trailing-whitespace` hooks pass cleanly.

### Removed
- Removed `.github/dependabot.yml`, `template/.github/dependabot.yml.jinja`, `.github/workflows/dependabot-verify.yml`, and `template/.github/workflows/dependabot-verify.yml.jinja`.

## [0.8.1] - 2026-12-13

### Fixed
- `tests/test_fixtures.sh` now creates an empty baseline git commit (`git commit --allow-empty`) alongside the repo-local git identity in fixture checkouts (including the cross-directory `ccache` clones) so Nimble 0.16.x (shipped with Nim 2.2.6) does not fail `readPackageInfo` with `Failed to get VCS revision of your project!` on unborn git repositories while keeping scaffolded files unstaged for onboarding checks.
- Forced-portable `nimble test` crashed on Nim 2.4.x with `vm.nim(1613, 15) `savedPC < 0`` (NimScript VM assertion) because `runSuite` used an early `return` inside its `try/finally`; the branches are now an `if/elif/else` chain with identical behavior. Reproduced and verified locally on Nim 2.4.2 and 2.2.12 (macOS arm64); 2.2.6 and 2.0.x have no macOS arm64 binaries so they are covered only by CI. Polyform CI gains a `fixture-pure-nim` job on Nim 2.2.6 (new, unrun until pushed).
- `nimble test` / `testFast` no longer hard-fail on hosts without GNU `timeout`/`gtimeout` (stock `macos-*` runners, Windows); they fall back to a portable bounded runner instead of refusing to run. Verified locally on macOS with `gtimeout` hidden from PATH; the macOS CI job is new and unrun until pushed, and the Windows path is only cross-compile checked, never run.

### Added
- `template/scripts/bounded_run.nim.jinja` (Nim-only): portable `std/osproc` runner with null stdin, SIGTERM then kill after a 10s grace, exit 124 and the same `TIMEOUT: <suite> exceeded <N>s` report. GNU `timeout` is still preferred when present.
- `<PACKAGE>_FORCE_PORTABLE_TIMEOUT=1` forces the portable runner; `tests/test_fixtures.sh` exercises it on every Nim fixture, and CI runs `fixture-pure-nim` on `macos-latest` without coreutils.

## [0.8.0] - 2026-12-12

### Added
- **Fast Unit-Test Bundler (`nimble testFast` / `just test-fast`) & Content-Addressed Static C Archive Cache:**
  - Extended `template/{{ package_name }}.nimble.jinja` to discover `tests/unit/t*.nim` alongside `tests/t*.nim`, factored `extraCompileFlags` into `runSuite` (preserving bounded timeouts without duplicating timeout logic), and added `unitTestSuites()`, `runBundledSuites()`, and `task testFast` (`just test-fast` in `template/justfile.jinja`).
  - Added `template/scripts/build_c_archive.py.jinja` (excluded when `not has_c_cpp` in `copier.yml`) and `just build-c-archive` to compile and cache content-addressed `.a` archives keyed by compiler identity, flags, headers, and C sources with `-ffile-prefix-map` and atomic `os.replace` publishing.
  - Documented `just test-fast`, `just build-c-archive`, and cross-workspace `ccache` / `NIMCACHE` conventions in `template/AGENTS.md.jinja` and `template/NEXT_STEPS.md.jinja`.
  - Added `tests/unit/` discovery, `nimble testFast` timeout negative control, and cross-directory C archive cache hit, header-invalidation, and missing-source negative controls to `tests/test_fixtures.sh`.
- **Universal Cross-Directory `ccache`, `-ffile-prefix-map`, and Strand-Safe `NIMCACHE` Isolation:**
  - Added `template/config.nims.jinja` (excluded for non-Nim projects via `copier.yml`) to auto-detect standard `ccache` wrapper directories, apply `-ffile-prefix-map` from the physical project root to `/{{ package_name }}`, and populate `CCACHE_BASEDIR`, `CCACHE_NOHASHDIR`, and `CCACHE_SLOPPINESS` even outside `direnv` sessions (honoring `CCACHE_DISABLE=1` and `POLYFORM_NO_CCACHE=1`).
  - Added `ccache` launcher detection and `-ffile-prefix-map` compile options to `template/CMakeLists.txt.jinja` and `-ffile-prefix-map` with canonical physical `ROOT_DIR` (`pwd -P`) to `template/scripts/compile_wasm.sh.jinja`.
  - Added `--path:"src"` to `template/nim.cfg.jinja` and resolved canonical `parentDir(thisDir())` paths in `template/tests/config.nims.jinja`.
  - Updated `template/.envrc.jinja` to resolve canonical physical `PROJECT_ROOT` (`pwd -P`), scope `CACHE_ROOT` by a 12-char `WORKSPACE_HASH`, isolate `NIMCACHE` to `$PROJECT_ROOT/nimcache`, configure `CCACHE_BASEDIR="$PROJECT_ROOT"` with `ccache` `PATH_add` discovery, and export `-ffile-prefix-map` in `CFLAGS`/`CXXFLAGS` idempotently.
  - Added cross-directory `ccache` reuse verification (two different directory depths) and `CCACHE_DISABLE=1` negative control to `tests/test_fixtures.sh`.

### Fixed
- **Hermetic Git Identity in Fixture Harness & Actionable `finish-onboarding` Failure:** `tests/test_fixtures.sh` now sets a repo-local `user.name`/`user.email` in each rendered fixture, so the onboarding lifecycle no longer fails on runners without a global git identity (CI `fixture-pure-nim`). `scripts/onboard.py finish` now reports a failed `git commit` with remediation steps (set `git config user.name/user.email`, then commit the staged changes manually with the printed message) instead of a raw traceback.
- **Portable & Self-Describing `testFast`/ccache/C-Archive Fixture Checks:** Replaced BSD-only `find -perm +111` with `-perm -u+x` (GNU find rejects `+111`, which the `|| true` hid), made the C archive inode/mtime probe try GNU `stat -c` before BSD `stat -f`, and made the post-`testFast` assertions in `tests/test_fixtures.sh` emit explicit `ERROR:` messages instead of exiting silently. The generated `megatest.nim` driver is now deleted right after compilation so it cannot outlive a timed-out run. The Linux-only CI failure of the `testFast` stage is still under investigation; these changes do not claim to be its confirmed root-cause fix.

### Removed
- **Duplicate Static `template/nim.cfg`:** Removed obsolete `template/nim.cfg` superseded by `template/nim.cfg.jinja`.

## [0.7.0] - 2026-11-14

### Added
- **Hardened Onboarding & Upgrade Protocol with Dynamic Migration Playbooks:** Enhanced `scripts/onboard.py` and `template/scripts/onboard.py.jinja` with automated git delta inspection (`git status --porcelain`, `git diff --stat`, and conflict marker detection), embedded version highlights span catalog (v0.5.0, v0.6.0, v0.7.0), and comprehensive `ONBOARDING.md` upgrade playbook generation. Tailored Phase 2 project hydration in `template/ONBOARDING.md.jinja` across all four language facets (Nim core, TypeScript/WASM, Python ctypes/naganim, and HeaderKit foreign C ABI tripwires). Fixed subshell variable scoping in `template/justfile.jinja` `update-template` recipe by standardizing on `#!/usr/bin/env bash` execution, and added `--no-commit` pass-through flag to `finish-onboarding`.
- **Active Onboarding & Template Upgrade Protocol with Git Commit Trailers:** Added `template/ONBOARDING.md.jinja` containing self-destructing instructions for AI coding assistants to verify out-of-the-box baselines, interview operators to hydrate `AGENTS.md` with domain abstractions, and configure conditional features (such as `gh-krun-runner` runner topology). Linked via prominent banner at line 1 of `template/AGENTS.md.jinja`. Added `scripts/onboard.py` and `just finish-onboarding` recipe to delete `ONBOARDING.md`, cleanly strip the banner from `AGENTS.md`, and record RFC 822 `Polyform-Template-Ref:` and `Polyform-Onboarded-At:` git commit trailers. Enhanced `just update-template` to re-arm the onboarding directive and generate version-bounded upgrade delta playbooks (`rearm --from <prev> --to <new>`).
- **Ephemeral Apple Silicon GPU Runner Profile (`gh-krun-runner`) [Experimental / WIP]:** Added optional `ci_gpu_runner` Copier intake option (`krun_apple_silicon`, default `none`) providing dedicated hardware-accelerated CI (`.github/workflows/gpu-ci.yml`) targeting `runs-on: [self-hosted, linux, arm64, gpu]`. Eliminates expensive GitHub Actions macOS minutes (10x billing multiplier) and cloud GPU runner billing by executing inside isolated Linux ARM64 microVMs on Apple Silicon hosts via `krunkit` + Virtio-GPU Venus (`virglrenderer` + `MoltenVK`) exposing `/dev/dri/renderD128` with Vulkan 1.3 compute. Notes operational prerequisite: host macOS Apple Silicon machine must be booted and running the daemon for CI jobs to execute. Enforces strict microVM sandbox boundaries (`gvproxy` network isolation with RFC 1918 dropped and outbound HTTPS only, APFS CoW ephemeral disk clones destroyed upon job completion, single-concurrency host GPU mutex locking, and read-only host model weights mounts). Added `test-gpu` recipe to downstream `justfile`, added intake heuristics to `PROMPT_SCAFFOLD.md`, and documented runner setup in `NEXT_STEPS.md`, `AGENTS.md`, and Starlight reference docs.

## [0.6.0] - 2026-11-12

### Added
- **Bounded Per-Suite Nim Test Runner:** `template/{{ package_name }}.nimble.jinja` now routes every test suite through `runSuite`, which compiles each suite (unbounded) and runs it under GNU `timeout --kill-after=10 <secs>` (default 300s) with stdin redirected from the null device. Timeouts (exit 124/137) report `TIMEOUT: <suite> exceeded <N>s` and fail the task; `<PACKAGE>_TEST_TIMEOUT=<secs>` overrides the budget (`=0` is the only opt-out); a missing `timeout`/`gtimeout` fails fast instead of running unbounded. `tests/test_fixtures.sh` asserts the contract with hanging-suite, stdin, and malformed-override negative controls, and downstream `AGENTS.md` / `NEXT_STEPS.md` document the pattern.

## [0.5.0] - 2026-11-11

### Added
- **Universal Nim Test Cache & Binary Auto-Cleanup:** Isolated Nim build and test compilation caches to project-scoped `nimcache/tests/$projectName` via `template/tests/config.nims.jinja` and `--nimcache:"nimcache/$projectName"` in `template/nim.cfg.jinja`, eliminating multi-gigabyte disk exhaustion caused by leaked `~/.cache/nim/test_*` build caches across downstream projects.
- **Automatic Test Binary Pruning & Cache Recipes:** Added automatic post-test binary pruning in `template/{{ package_name }}.nimble.jinja` and `just test-nim`, added `just clean-cache` recipe across root and template justfiles, and updated `clean` to purge `nimcache/` and any stray test binaries.
- **Declarative Repository Protection & Branch Rulesets:** Added `.github/rulesets/main-protection.json` and downstream template `template/.github/rulesets/main-protection.json.jinja` enforcing branch deletion prevention, non-fast-forward push blocking, and required `Secrets Scan` status checks on the default branch with repository admin bypass.
- **Automated Protection Manager (`scripts/protect_repo.py`):** Added idempotent Python CLI utility (`scripts/protect_repo.py` and downstream template `template/scripts/protect_repo.py.jinja`) with `--check` drift audit mode and `--apply` configuration mode for GitHub Secret Scanning, Push Protection, and branch protection rulesets via `gh api`.
- **Branch Protection & Audit Recipes:** Added `protect-repo` and `check-protection` recipes across root `justfile` and downstream `template/justfile.jinja`.
- **Standalone CI Secrets Scan:** Added dedicated `Secrets Scan` job running Gitleaks v8.24.0 in root `.github/workflows/ci.yml` matching downstream templates for consistent ruleset status check verification.
- **Root Astro Starlight Documentation Site & GitHub Pages Workflow:** Added `docs/` (`package.json`, `astro.config.mjs`, `tsconfig.json`, `src/content.config.ts`, `index.mdx`, `guide/getting-started.md`, `guide/flavors-and-facets.md`, `reference/copier-options.md`, `reference/downstream-docs.md`) and `just docs` / `just docs-build` recipes documenting Polyform's Copier options, 4 architectural flavor presets, and composable language/bridge facets, and replaced the legacy MkDocs `.github/workflows/docs.yml` with an Astro Starlight GitHub Pages deployment workflow (`actions/upload-pages-artifact@v3` + `actions/deploy-pages@v4` with Node.js 22 for Astro 7 compatibility).

### Changed
- **Composable Multi-Target Framing & Terminology Overhaul:** Overhauled `README.md`, `PROMPT_SCAFFOLD.md`, and Starlight documentation to adopt composable multi-target framing across Nim, Python, TypeScript/WASM, C/C++ HeaderKit FFI, and Embedded RTOS, purged legacy "polyglot" terminology, expanded the Composable Facet Matrix architecture documentation, and added documentation site badges.
- **HeaderKit v0.51.0 PyPI Dependency:** Updated `headerkit` minimum version to `>=0.51.0` in `template/pyproject.toml.jinja` and `template/justfile.jinja`.

### Fixed
- **Docs Deployment Node 24 & Playwright Chromium:** Upgraded `node-version` to `24` in `.github/workflows/docs.yml` and `template/.github/workflows/docs.yml.jinja` for Astro 7 compatibility, and installed Playwright Chromium dependencies (`cd docs && npx playwright install --with-deps chromium`) to support headless Mermaid diagram rendering.

## [0.4.0] - 2026-11-03

### Added
- **HeaderKit v2 `[[targets]]` Declarative Schema:** Upgraded `template/headerkit.toml.jinja` to the HeaderKit v2 declarative configuration standard (`backend = "libclang"`, `headers`, `include_dirs`, and `[[targets]]` definitions with `name`, `writer = "nim"`, `output = "src/{{ package_name }}/bindings.nim"`, and conditional `options = { embedded = true }`).
- **HeaderKit v2 PyPI Dependency:** Pinned `headerkit>=0.50.0` in `template/pyproject.toml.jinja` (`[project.optional-dependencies] dev`) and `template/justfile.jinja` setup recipe for declarative C/C++ HeaderKit bindings.
- **HeaderKit v2 Generator Invocation:** Updated `template/scripts/generate_bindings.py.jinja` and `template/justfile.jinja` (`gen-bindings`) to invoke `headerkit generate` directly against declarative `headerkit.toml` configuration with script fallback.
- **Default Dotfile & Swarm Artifact Ignore Posture:** Configured `template/.gitignore.jinja` to ignore all dotfiles and dotdirectories (`.*`) by default with explicit opt-ins (`!.gitignore`, `!.editorconfig`, `!.envrc`, `!.pre-commit-config.yaml`, `!.copier-answers.yml`, `!.github/`, `!.momus.yaml`). Automatically ignores swarm ceremony artifacts (`garden.toml`, `garden-swarm.json`, `garden-prompts.md`, `implementation_plan.md`, `understanding.md`, `audit_report.md`, `adversarial_code_review_plan.md`) across downstream repositories.
- **Composable `.envrc` Development Environment:** Added `template/.envrc.jinja` generating isolated development workspaces with `CACHE_ROOT` caching, `NIMCACHE` directory, `ccache` integration for C/C++ and Nim compilers, `uv clone` virtualenv pathing for Python, and `node_modules/.bin` pathing for TypeScript.
- **Direnv Automation & Local Overrides:** Added automatic `direnv allow` post-copy task in `copier.yml` and ignored `.env.local` / `.envrc.local` in `template/.gitignore.jinja`.

### Fixed
- **HeaderKit Include Prefix Stripping:** Added `strip_include_prefixes = ["include"]` to `options` under `[[targets]]` in `template/headerkit.toml.jinja` to strip redundant directory prefixes from generated C import headers.
- **Repository Hygiene & Swarm Artifact Untracking:** Removed legacy swarm ceremony files from git tracking (`audit_report.md`, `design.md`, `garden-swarm.json`, `implementation_plan.md`, `understanding.md`) and added them to root `.gitignore`.
- **HeaderKit Embedded Target Option:** Configured `options = { embedded = true }` under `[[targets]]` in `template/headerkit.toml.jinja` to align with HeaderKit v2 `NimWriter.options` schema without triggering LLVM target triple normalization errors.
- **Jinja Formatting & Hatchling Wheel Metadata:** Formatted `template/tests/config.nims.jinja` and `template/src/{{ package_name }}/bindings.nim.jinja` with precise Jinja whitespace stripping to satisfy `nph` code formatter checks across all fixture combinations, and enabled `allow-direct-references = true` under `[tool.hatch.metadata]` in `template/pyproject.toml.jinja` to support direct Git references.

## [0.3.1] - 2026-10-31

### Added
- **Embedded Freestanding RTOS Profile (`has_embedded`):** Added `has_embedded` boolean facet in `copier.yml` configuring standalone ARC compiler profiles (`template/embedded.cfg.jinja` with `--os:standalone --mm:arc --exceptions:goto --threads:off -d:useMalloc --header`), automated CMake freestanding C translation and static library targets (`CMakeLists.txt.jinja`), and `headerkit.toml` embedded target orientation.
- **High-Level DSL Overlay Scaffolding:** Scaffolded `template/src/{{ package_name }}/dsl.nim.jinja` and `template/tests/test_dsl.nim.jinja` providing idiomatic Nim abstractions cleanly decoupled from foreign C FFI stubs.

### Fixed
- **Bindings Destination Path & Overwrite Protection:** Updated `template/scripts/generate_bindings.py.jinja` to generate foreign FFI bindings into `src/{{ package_name }}/bindings.nim` rather than clobbering the root module `src/{{ package_name }}.nim`, and re-exported `bindings` and `dsl` from `src/{{ package_name }}.nim.jinja`.
- **C Source & Include Compilation in Test Suite:** Configured `template/tests/config.nims.jinja` with `cincludes` and `compile` switches for C/C++ HeaderKit bindings to ensure standalone tests link foreign symbols cleanly without duplicate compile pragmas.

## [0.3.0] - 2026-10-31

### Changed
- **`naganim` Python Bridge Strategy (`elijahr/naganim`):** Standardized the default `python_bridge_strategy` option, template bridge loader (`template/src_py/{{ package_name }}/__init__.py.jinja`), Nim bridge strategy constant (`template/src/{{ package_name }}.nim.jinja`), and test fixtures (`template/tests_py/test_{{ package_name }}.py.jinja`, `tests/test_fixtures.sh`) on `naganim` (`elijahr/naganim`).

### Added
- **Free-Threaded Python (`3.13t`, `3.14t` / PEP 703 `nogil`) CI & Wheel Matrix:** Added `python_freethreaded_ci` option in `copier.yml` (default `true`) expanding `template/.github/workflows/ci.yml.jinja` `test-python` matrix to `["3.12", "3.13t", "3.14t"]` and enabling `CIBW_ENABLE: cpython-freethreaded` in `template/.github/workflows/cibuildwheel.yml.jinja` (upgraded to `cibuildwheel==2.23.3`).
- **Nimony (Nim 3.0 Preview) Compatibility CI & Justfile Recipe:** Added `nimony_ci` option in `copier.yml` (default `true`) adding a Nimony 3.0 / strict definitions check step in `template/.github/workflows/ci.yml.jinja` and a `check-nimony` recipe in `template/justfile.jinja`.
- **`naganim` Python Bridge Strategy & 3-State Thread-Safe `NimMain()` Barrier:** Added `naganim` as the default `python_bridge_strategy` in `copier.yml` and guarded `nim_init()` in `template/src/{{ package_name }}.nim.jinja` with a 3-state atomic spin-wait barrier (`gNimMainState`) so concurrent free-threaded Python callers wait until `NimMain()` finishes before invoking exported Nim procedures.

### Removed
- **Legacy `nimpy` Bridge Option:** Removed the unimplemented `nimpy` choice from `python_bridge_strategy` in `copier.yml` in favor of `naganim` (bidirectional CPython `abi3`/`abi3t` + CFFI + lock-free asyncio bridge) and `ctypes_cabi`.

## [0.2.2] - 2026-10-28

### Fixed
- **Atomic Gitleaks Download Upgrades:** Refactored Gitleaks CI download in `template/.github/workflows/ci.yml.jinja` to assign `GITLEAKS_VERSION` variable, preventing Renovate replacement from producing mismatched tarball download URLs (HTTP 404).
- **Universal Toolchain Setup Acceleration:** Added `repo-token: ${{ secrets.GITHUB_TOKEN }}` to all secondary `setup-nim-action` steps across `template/ci.yml.jinja` (`test-python`, `test-typescript`), `template/docs.yml.jinja`, and root workflows (`docs.yml`, `release.yml`).
- **Template CI Gating:** Expanded `paths:` triggers in `.github/workflows/dependabot-verify.yml` to monitor template payload files (`template/.github/dependabot.yml.jinja`, `template/.github/renovate.json.jinja`).
- **Parser Robustness:** Hardened `.copier-answers.yml` Renovate regex in downstream template to cleanly strip `.git` extensions, support SSH git URLs, and tolerate inline comments.

## [0.2.1] - 2026-10-28

### Added
- Renovate Template Tracking & Regex Managers: Configured Renovate custom regex managers in root `.github/renovate.json` to monitor dependencies across `template/` payload files (`package.json.jinja`, `pyproject.toml.jinja`, `.github/workflows/*.yml.jinja`, `.pre-commit-config.yaml.jinja`).
- Downstream Continuous Template Upgrades: Added regex manager in `template/.github/renovate.json.jinja` matching `.copier-answers.yml` (`_commit` / `_src_path: gh:axiomantic/polyform`) to automatically submit PRs with `just update-template` instructions whenever upstream Polyform releases a new version.
- Renovate Schema Validation: Purged unsupported top-level `nimble` key and added `renovate-config-validator` CI verification in `.github/workflows/dependabot-verify.yml` and downstream template.

### Fixed
- Fast Runner Setup: Added `repo-token: ${{ secrets.GITHUB_TOKEN }}` to `setup-nim-action` in root `.github/workflows/ci.yml` to prevent runner timeouts when downloading Nim toolchain assets.

## [0.2.0] - 2026-10-27

### Added
- Composable Multi-Facet Scaffolding: Decoupled monolithic flavors into independent composable facet flags (`has_nim`, `has_python`, `has_typescript`, `has_c_cpp`) with conditional bridge strategies (`ts_bridge_strategy`, `python_bridge_strategy`, `c_binding_strategy`).
- Modular Justfile Targets: Added modular language test (`test-nim`, `test-py`, `test-ts`), lint (`lint-nim`, `lint-py`, `lint-ts`), and format recipes in `template/justfile.jinja`, dynamically bound to top-level `test`, `lint`, and `fmt`.
- Composable CI Workflows: Refactored `template/.github/workflows/ci.yml.jinja` into independent matrix jobs (`test-nim`, `test-python`, `test-typescript`) rendered conditionally according to active facets and bridge strategies.
- Expanded Fixture Verification: Six canonical fixture profiles (`fixture-pure-nim`, `fixture-pure-py`, `fixture-pure-ts`, `fixture-nim-ts`, `fixture-nim-py`, `fixture-nim-c`) with negative control assertions ensuring zero language carcasses in single-facet downstream repositories.

### Fixed
- Root Workflow CI Fixes: Added `setup-just@v2` action to `.github/workflows/ci.yml` before fixture execution.
- Bootstrap Workflow: Removed invalid job-level `hashFiles()` evaluation from `.github/workflows/bootstrap.yml`.
- Root Docs & Release Workflows: Added existence guards to prevent failing on non-existent `mkdocs.yml` or root `.nimble` builds in Copier template repository.

## [0.1.6] - 2026-10-26

### Changed
- Default Momus Review Model: Updated default `momus_model` in `copier.yml` to `~anthropic/claude-sonnet-latest` (OpenRouter family-floating alias for latest Claude Sonnet). Updated `PROMPT_SCAFFOLD.md` and test fixture matrix assertions.

## [0.1.5] - 2026-10-26

### Added
- Momus Environment Scoping: Added `environment: code-review` and `secrets: inherit` to `.github/workflows/momus.yml.jinja` to support repositories with scoped environment secrets out of the box.

## [0.1.4] - 2026-10-25

### Security
- Momus Workflow Hardening: Added default-deny `permissions: {}` at top-level, PR-level concurrency control, coarse pre-filtering `if:` condition at caller job level to prevent bot spam or non-trigger comments from scheduling runner VMs, and explicit `only_collaborators: true` to prevent external PRs from draining LLM API quotas.
- Fleet Workflow Hardening: Declared top-level `permissions: {}` across all template workflows (`ci.yml.jinja`, `cibuildwheel.yml.jinja`, `docs.yml.jinja`, `auto-tag.yml.jinja`, `dependabot-verify.yml.jinja`) and root workflows, strictly granting least-privilege permissions only at job level.
- Shell Injection Sanitization: Sanitized expression interpolations in `bootstrap.yml` to pass dynamic values strictly via `env:` blocks rather than inline inside bash `run:` scripts.
- Documentation & Guidance: Updated `NEXT_STEPS.md.jinja` and `AGENTS.md.jinja` with security gating details (collaborator gating and maintainer `/ai-review` triggering on external forks).

## [0.1.3] - 2026-10-25

### Fixed
- Dependency Automation: Purged unsupported `package-ecosystem: "nimble"` from `.github/dependabot.yml.jinja` to prevent GitHub Dependabot schema errors.
- Dependabot Configuration: Kept Dependabot strictly scoped to supported ecosystems (`github-actions`, plus `npm` and `pip` when appropriate).

### Added
- Renovate Configuration: Added `.github/renovate.json.jinja` and root `.github/renovate.json` with native `nimble.enabled: true` for Renovate bot integration.
- Dependency Verification: Updated `dependabot-verify.yml` to validate both Dependabot and Renovate configurations and assert absence of unsupported ecosystems.

## [0.1.2] - 2026-10-25

### Added
- Gitleaks secret scanner integration: v8.24.0 in `.pre-commit-config.yaml.jinja`, `gitleaks/gitleaks-action@v2` job in `ci.yml.jinja`, and `check-secrets` recipe in `justfile.jinja` and root `justfile`
- Default Momus model updated to `anthropic/claude-sonnet-5` in `copier.yml`
- `PROMPT_SCAFFOLD.md` AI assistant protocol with directory guard, global AGENTS.md greenfield invariant, Copier schema question proxying, and setup/test verification
- AI Coding Assistant scaffolding documentation in `README.md`
- Polyform root fixture matrix test runner (tests/test_fixtures.sh), root justfile fixture recipes, and GitHub Actions CI fixture matrix verification for pure_nim, nim_ts_wasm, nim_python_wheel, and headerkit_binding (Task 3.2)
- Root Copier megatemplate specification (`copier.yml`) supporting `pure_nim`, `nim_ts_wasm`, `nim_python_wheel`, and `headerkit_binding`.
- Template payload directory (`template/`) with `.copier-answers.yml.jinja` for upstream continuous upgrade tracking.
- Compiler build configuration (`template/nim.cfg`) with deterministic ORC memory management and threading.
- Initial project structure from template.
- Baseline template files and canonical justfile across all flavors (Task 1.2)
- Implement Flavor B (Nim + TypeScript/WASM bridge) with ESM packaging, Vite runtime, and Vitest suite (Task 2.1)
- Flavor D (HeaderKit C/C++ Binding Extension): headerkit.toml.jinja, include/ C header and implementation, bindings generator script, and test_tripwire symbol verification (Task 2.3)
- GitHub Web UI auto-hydration workflow (.github/workflows/bootstrap.yml) with self-deletion and .copier-answers.yml upstream recording (Task 3.1)
- Implement Flavor C (Nim Native Python Wheel) with scikit-build-core, CMake, ctypes, and pytest (Task 2.2)
- Integrate native Dependabot Nim ecosystem and purge Renimble legacy workflows (Task 4.1)
- Clean root legacy artifacts and establish Polyform storefront (Task 5.2)
- Add Astro Starlight documentation portal templates, tools/docgen.nim, and rendered repo GitHub Actions workflows (ci.yml, docs.yml, auto-tag.yml, momus.yml) (Task 5.1)
- Harden fixture test harness to test Starlight docs build and assert CI workflows, eliminating green mirage (Task 5.3)
- Momus configuration options (.momus.yaml), persistent NEXT_STEPS.md onboarding checklists, update-template recipe, and post-copy tailored ANSI terminal Rider
- Add optional justfile.local extension hook to template and root justfiles for local recipe overrides
- Remediate advanced code review findings (WASM export, FFI lifetime, VitePress purge, docgen paths, CI ordering)

### Removed
- Deprecated template-cleanup.yml workflow and template-cleanup-marker (superseded by bootstrap.yml) (Task 3.1)

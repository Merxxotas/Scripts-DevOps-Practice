# 2026 Repository Hardening & Production Parity Roadmap

Branch: `docs/odd-hardening-plan` (prep) -> one branch per child issue below
Tracking Epic: https://github.com/Merxxotas/Scripts-DevOps-Practice/issues/108 (`#108`)
Delivery Strategy: `stacked-to-main` (one focused PR per child issue, capped at `<= 400` changed lines)

---

## Specs

- **S1 — Clean ODD baseline:** Remove the 23 superseded historical tracking files in `odd/` (`odd/AUDIT-FOLLOW-UP.md` and the 22 prior `odd/tasks/*.md` records, migrating remaining `audit-remediation.md` closure/follow-ups below) while keeping `odd/METHODOLOGY.md` and updating [`AGENTS.md`](../../AGENTS.md) to point here.
- **S2 — Public GitHub Issue tracking:** Track the entire hardening roadmap publicly via Tracking Epic `#108` and scoped child issues `#109`–`#124` (one PR per child issue, linking `Closes #<n>`).
- **S3 — Human-readable PR size ceiling:** Every child PR **must stay `<= 400` changed lines** (`additions + deletions`), except explicit pure-deletion cleanup PRs documented with `size:exception`.
- **S4 — Methodology compliance:** Every PR follows ODD (`AGENTS.md` §2, `odd/METHODOLOGY.md`) and [`CONTRIBUTING.md#merge-flow`](../../CONTRIBUTING.md#merge-flow): feature branch from `main`, RED -> GREEN -> REFACTOR tests against public interfaces, Conventional Commits (no `Co-Authored-By`), explicit `Risk:` line, hosted multi-OS CI on the exact PR head, GitHub Copilot review (or documented quota exception), native RDD where high-risk applies, and post-merge CI verification on `main`.
- **S5 — Stateless VPS continuity:** All issue specs, ordering constraints, file targets, and verification criteria live in this file and GitHub Issues `#108`–`#124` so a fresh session on a remote VPS needs no local Engram history.

---

## Tasks

> Execute in the order below (notably `#111` before `#113` so Stage 3 mirror deletion avoids editing duplicated Python files twice).

| ID | Issue | PR Scope (`<= 400` lines) | Priority | Branch | Route | Risk Line | Status |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| T1 | `#108` | Prune 23 closed `odd/` logs, add this plan, update `AGENTS.md` | Prep | `docs/odd-hardening-plan` | inline | `Risk: none` (pure archival removal + tracking doc; `size:exception` for deletions) | done (PR #125) |
| T2 | `#109` | Fix `require_value "$1" "$#"` in modules 4, 7, 8, 9 + RED/GREEN tests | P0 | `fix/bash-require-value-guards` | inline | `Risk: item 3 (shared CLI parser)` | done |
| T3 | `#110` | Guard trailing flag `$2` in `db_backup.sh` and `system_monitor.sh` | P0 | `fix/bash-trailing-arg-guards` | inline | `Risk: item 3 (CLI flag parser)` | done |
| T4 | `#111` | Remove Stage 3 code mirror, `sync-stage3.sh`, `New-Addittions/`, broken `setup.sh` | P1 | `refactor/cpu-monitor-remove-stage3-mirror` | inline | `Risk: item 5 (container build context)` | done |
| T5 | `#112` | Fix `Show-DiskSection` + `Darwin` in `system_monitor.ps1`; `/proc/stat`, `((killed++))`, CSV `aggregate` in `.sh` | P0 | `fix/cpu-monitor-native-parity` | inline | `Risk: item 3 (Stage 1 output contract)` | done |
| T6 | `#113` | Fix Python Module 5 `--force`, CSV `aggregate`, logging, 6 `mypy` errors, `pyproject.toml`, `>=80%` cov | P0 | `fix/cpu-monitor-python-hardening` | inline | `Risk: item 3 (Python CLI & CSV contract)` | done |
| T7 | `#114` | Fix `cleanup_logs.ps1` StrictMode `$Verbose`, `ConvertTo-Json`, and Bash JSON/CSV escaping | P0 | `fix/log-cleanup-json-and-strictmode` | inline | `Risk: item 3 (JSON/CSV & -Verbose)` | done |
| T8 | `#115` | Fix `health_check.sh` `000`/SSL port, `git_deploy.sh` stdout leaks, `k8s_monitor` fail-closed `kubectl` | P0 | `fix/monitors-json-and-k8s-failclosed` | inline | `Risk: item 3 (JSON & exit-code contract)` | done |
| T9 | `#116` | Add JSON/CSV escaping in modules 1, 3, 4, 7-PS, 8 + fail-closed `get_file_size` in `log_rotate.sh` (stacked: `9a` Mod 1+7-PS, `9b` Mod 3, `9c` Mod 4, `9d` Mod 8) | P0 | `fix/monitors-structured-output-escaping` | inline | `Risk: item 3 (JSON/CSV format)` | in-progress (9a #134, 9b #135 merged; 9c ready) |
| T10 | `#117` | Fix `EventOps-Go` `logger` race/nil-panic, `watcher.Stop` panic/Rename, Linux case matching | P0 | `fix/eventops-go-logger-watcher-races` | inline | `Risk: item 4 (concurrency & watcher)` | pending |
| T11 | `#118` | Bound `EventOps-Go` `ExecuteAsync`, fix 64 KB scanner, graceful drain, `main` cov `>=70%` | P0 | `fix/eventops-go-bounded-executor` | inline | `Risk: item 4 (executor & shutdown)` | pending |
| T12 | `#119` | Remove `bash -c`/`shell=True` in CPU Monitor + PID guardrails + `git_deploy.sh` subtree check | P0 | `fix/security-cpu-monitor-and-guardrails` | inline | `Risk: item 2 (exec & guardrails)` | pending |
| T13 | `#120` | Add EventOps Python rule safety parity, Go `EvalSymlinks`, strict `Content-Length`, root `eventops.py` | P0 | `fix/security-eventops-parity-and-framing` | inline | `Risk: item 2 (validation & framing)` | pending |
| T14 | `#121` | Pass HTTP headers via `curl -K -` stdin (Mod 1); support `.my.cnf`/`.pgpass` (Mod 3) | P0 | `fix/security-credential-handling` | inline | `Risk: item 2 (credential transport)` | pending |
| T15 | `#122` | Close CI gaps (`shellcheck` tests, `mypy`, `gofmt`, Docker build), Dependabot, `concurrency:`, security scans | P1 | `ci/close-workflow-and-security-gaps` | inline | `Risk: item 5 (CI/CD & deps)` | pending |
| T16 | `#123` | Isolate `test_service_monitor.ps1`, expand `test_kill_high_cpu.ps1`, real `fsnotify` test, contract tests | P1 | `test/host-isolation-and-contracts` | inline | `Risk: item 6 (test coverage & contracts)` | pending |
| T17 | `#124` | Fix broken `LAB3_GO_VS_PYTHON.md`, expand Lab 1s (Mods 6/9/10), align `AGENTS.md` & `MODULES.md` | P2 | `docs/fix-labs-and-metadata-drift` | inline | `Risk: none` | pending |

---

## Resume Protocol (Fresh Session / VPS Without Engram)

1. Read [`AGENTS.md`](../../AGENTS.md), [`CONTRIBUTING.md`](../../CONTRIBUTING.md#merge-flow), and this file (`odd/tasks/hardening-2026.md`).
2. Pull latest `main` (`git checkout main && git pull --ff-only`) and inspect Epic `#108` (`gh issue view 108`) to pick the next unchecked child issue in order.
3. Read the exact child issue (`gh issue view <num>`) and inspect the cited source/test files before editing.
4. Create the issue branch from `main`, observe **RED** test failure first, implement the scoped fix, run module linters/tests locally, and verify `git diff --stat main` stays `<= 400` changed lines (`additions + deletions`).
5. Update the task row in `odd/tasks/hardening-2026.md` and append a brief evidence line under `## Log` in the same PR (or close it out at the end of the campaign by removing `odd/tasks/hardening-2026.md` once `#108` is completed).
6. Only push, open a PR (`Closes #<num>`), verify Copilot review + CI, and merge when authorized by the user (`AGENTS.md` §10).

---

## Log

### L1 — 2026-12-03 · Roadmap Initialization
- **Origin:** Adversarial read-only repository audit (overall score `2.6/5`) identified systemic contract drift, broken Bash/PowerShell/Go/Python behaviors, shell/credential security issues, CI/test blind spots, and stale tracking history.
- **Actions:** Created GitHub Epic `#108` and scoped child issues `#109`–`#124` (`<= 400` lines/PR target); created `docs/odd-hardening-plan` from `main` (`5ee8791`); removed 23 obsolete `odd/` tracking files (`odd/AUDIT-FOLLOW-UP.md` + 22 `odd/tasks/*.md`, preserving the three locally excluded records in `.git/info/exclude` and keeping `odd/METHODOLOGY.md`); updated `AGENTS.md` pointer and authored this self-contained roadmap.
- **Verification (passive doc/cleanup exception):** No runtime code changed; structural verification checks `git status`, `git diff --stat`, English-only prose, zero `Co-Authored-By`, valid relative paths, and live `gh issue list` confirmation for `#108`–`#124`.

### L2 — 2026-12-04 · PR #125 Copilot Review Closure & Prior Audit Handoff
- **Prior `audit-remediation.md` closure:** `T1`–`T13` merged into `main` across PRs `#99`–`#105` through `5ee8791` (`T11` Compose via `#103`/`858e6b6`; `T12` `sync-wiki.yml` via `#104`/`c433528` with remote auth/clone verified on `main`; `T13` production-readiness checklists via `#105`/`5ee8791`). Remaining deferred follow-ups (EventOps-Go hardening and global metrics registry -> `#117`/`#118`/`#120`; Dockerfile/Compose validation and `sync-wiki.yml` orphan-page handling -> `#122`/`#124`) are tracked in Epic `#108`.
- **Copilot review triage (`PR #125`):** Updated `T1` status to `done (PR #125)`, updated the stale `module-5-capstone-shipment.md` path reference in `CHANGELOG.md` to reference the archived record, and preserved the `audit-remediation.md` handoff above.

### L3 — 2026-12-04 · Issue #109 (T2) — Bash `require_value` Guards
- **Changes:** Replaced `require_value "$1" "$#"` with `require_value "$@"` across all 16 option-parsing call sites in `service_monitor.sh` (4), `kill_high_cpu.sh` (2), `log_rotate.sh` (4), and `git_deploy.sh` (6), and added regression tests for trailing missing values, empty-string values, and valid zero/option inputs across all four `tests/test_*.sh` suites.
- **Verification:** Observed RED (`12`, `7`, `11`, `21` failures across modules 4/7/8/9), then GREEN (`74/0`, `84/0`, `94/0`, `124/0` pass/fail), `shellcheck -x` clean on all 8 scripts/tests, and differential checks against `main` confirmed unchanged exit codes/outputs for existing options.
- **Risk:** `Risk: item 3 (shared CLI argument parsing across modules 4, 7, 8, and 9)`

### L4 — 2026-12-04 · Issue #110 (T3) — Bash Trailing Argument Guards
- **Changes:** Added `require_value "$@"` across all 7 value-taking flags in `db_backup.sh`, and guarded `$# -ge 2` before reading `$2` in `--watch|-w`, `--export|-e`, `--kill|-k`, `--kill-signal|-s`, `--restart|-r`, and `--restart-cmd` in `system_monitor.sh`, preserving `--watch` default `2s` when passed last or before another flag.
- **Verification:** Observed RED (`24` failures in `test_db_backup.sh`, `13` in `test_system_monitor.sh`), then GREEN (`95/0` and `57/0` pass/fail), `shellcheck -x` clean on production scripts and `test_db_backup.sh` (plus `SC2317`-excluded clean on `test_system_monitor.sh`), and differential checks vs `main` matched.
- **Risk:** `Risk: item 3 (CLI flag parser in modules 3 and 5)`

### L5 — 2026-12-04 · Issue #111 (T4) — Remove Stage 3 Mirror & Dead Scaffolding
- **Changes:** Removed the duplicated `Stage3-Containerization/{pyproject.toml,src/,tests/}` tree, `sync-stage3.sh`, `tests/test_sync_stage3.sh`, `Stage4-CI-CD-Pipeline/setup.sh`, and stale `New-Addittions/` `.gitignore` rule (2,517 pure-deletion lines across 15 deleted files, `size:exception`; 218 changed lines across modified/renamed files). Relocated `.dockerignore` to the module root, updated `Dockerfile`, `docker-compose.yml` (including `pid: host` on `monitor-prod`), `.github/workflows/ci-cpu-monitor.yml`, `.github/dependabot.yml`, and Module 5 docs to build directly from `Stage2-Python-Unified`.
- **Verification:** `docker compose config` validated all profiles (`pid: host` present on `monitor-prod`), `docker build` (`runtime` and `test` stages) built from `Stage2-Python-Unified` with `--version` (`2.0.0`), `--format json` valid keys, and `45 passed` inside the test container (temp image/copy cleaned up); `shellcheck -x`, `PSScriptAnalyzer`, and `test_system_monitor.sh` (`57/0`) passed with zero stale references.
- **Risk:** `Risk: item 5 (container build context and module layout)`

### L6 — 2026-12-04 · Issue #112 (T5) — Stage 1 PowerShell & Bash Parity
- **Changes:** Fixed `Show-DiskSection`, `Show-DiskIoSection`, `Show-Display`, watch CSV 11-column appends (`Export-MonitorData -Append`), and `Darwin` `df -P -h` support in `system_monitor.ps1`. Fixed header version (`1.3.0`), 0.5s `/proc/stat` delta sampling including `irq`/`softirq`/`steal` (`PROC_STAT_FILE`), `kill_process_by_name()` iteration without subshell/`((killed++))` exit-1 failures, JSON `null` fallback for `N/A`, and `aggregate` CSV `ram_mb`/`instances` columns in `system_monitor.sh`. Added Display/CSV/watch tests in `test_system_monitor.ps1`, added aggregate CSV, multi-kill, synchronized delta-CPU, and JSON `null` tests plus `SC2317,SC2329` directive in `test_system_monitor.sh`.
- **Verification:** Observed RED (`23/3` PS1, `59/5` Bash, `shellcheck` `SC2317`), then GREEN (`28/0` PS1, `64/0` Bash), `shellcheck -x`, `bash -n`, `PSScriptAnalyzer`, and differential checks against `main`.
- **Risk:** `Risk: item 3 (Stage 1 Display and CSV output contract)`

### L7 — 2026-12-07 · Issue #113 (T6) — Stage 2 Python Hardening
- **Changes:** Added `instances` to `ProcessInfo` and populated CSV `aggregate` `instances` + `0.0` preservation; forwarded `--force` to `SystemMonitor.restart_process` (aborting on failed kill); exited `1` on `NoSuchProcess`/missing name in `kill`; replaced `print()`/`except Exception: pass` with `logging` and specific exceptions; appended watch-mode JSON arrays and CSV rows; fixed `mypy --strict` (`python_version = "3.10"`, `float(...)`, `dict[str, Any]`) and `pyproject.toml` (`3.10+`, `[tool.ruff.lint]`, repo URLs, `--cov-fail-under=80`); tightened `test_cli.py` and added `monitor.py`/`exporters.py` tests.
- **Verification:** Observed RED (`11 failed, 7 errors`), then GREEN (`55 passed`, `85.90%` cov: `cli.py` `92%`, `monitor.py` `80%`), `ruff check`, `ruff format --check`, `mypy --strict src`, and independent verifier probes in `/tmp` (0 blockers).
- **Risk:** `Risk: item 3 (Python CLI, exporter CSV contract, and error behavior)`

### L8 — 2026-12-07 · Issue #114 (T7) — Log Cleanup StrictMode, Escaping & Audit Diagnostics
- **Changes:** Replaced `$Verbose` StrictMode defect with script-scoped `$Script:IsVerbose`, switched `cleanup_logs.ps1` JSON output to `ConvertTo-Json -Depth 4`, added `ConvertTo-CsvField`, and surfaced `Write-AuditLog` errors on stderr once (`-ErrorAction Stop`). Added `json_escape` (RFC 8259 including control chars) and `csv_escape` in `cleanup_logs.sh`, and surfaced audit-log directory/write failures cleanly on stderr. Added regression tests across both suites.
- **Verification:** Observed RED (`75/3` Bash, `28/3` PS1), then GREEN (`80/0` Bash, `36/0` PS1), `shellcheck -x`, `PSScriptAnalyzer`, and independent verifier probes in `/tmp` (0 blockers).
- **Risk:** `Risk: item 3 (JSON/CSV serialization and PowerShell -Verbose behavior)`

### L9 — 2026-12-07 · Issue #115 (T8) — Monitors JSON, Stdout Isolation & Fail-Closed kubectl
- **Changes:** Normalized `health_check.sh` `000` status to `null`, added `json_escape`/`csv_escape`, parsed URL host/port for `ssl_expiry` (invoked once per run), and added `ConvertTo-CsvField`/`Write-HealthJson`/`Get-SslExpiry` port parsing in `health_check.ps1`. Isolated `git_deploy.sh`/`.ps1` subprocess and missing-tool output off JSON/CSV stdout and serialized `git_deploy.ps1` JSON via `ConvertTo-Json`. Made `k8s_monitor.sh`/`.ps1` fail closed (exit `2`) when `kubectl get pods` fails and checked `Test-Path Env:K8S_MONITOR_MOCK_PODS` plus `$humanMode` gating in `k8s_monitor.ps1`.
- **Verification:** Observed RED (`49/6` & `43/1` Mod 6; `126/3` & `52/1` Mod 9; `74/3` & `32/5` Mod 10), then GREEN (`57/0` & `44/0`, `130/0` & `54/0`, `77/0` & `38/0`), `shellcheck -x`, `PSScriptAnalyzer`, and independent verifier probes in `/tmp`.
- **Risk:** `Risk: item 3 (JSON/CSV schema and exit-code contract in modules 6, 9, and 10)`

### L10 — 2026-12-09 · Issue #116 (T9 · PR 9a/4) — Modules 1 & 7-PS Structured Output Escaping
- **Slicing decision:** User selected 4 stacked-to-main PRs (`<= 400` lines each) for `#116`: `9a` Modules 1 + 7-PS (`fix/monitors-structured-output-escaping`), `9b` Module 3 (`fix/db-backup-structured-output-escaping`), `9c` Module 4 (`fix/service-monitor-structured-output-escaping`), `9d` Module 8 (`fix/log-rotate-structured-output-escaping`, closing `#116`).
- **Changes (9a):** Added `json_escape`/`csv_escape`/`emit_structured_output` in `disk_monitor.sh`, wired `$script:HumanMode` gating + `ConvertTo-Json`/`ConvertTo-CsvField` output in `disk_monitor.ps1`, switched `kill_high_cpu.ps1` JSON/CSV serialization to `ConvertTo-Json`/`ConvertTo-CsvField`, and verified RED -> GREEN tests in `test_disk_monitor.{sh,ps1}` and `test_kill_high_cpu.ps1`.
- **Verification:** Observed RED (`test_disk_monitor.sh` ESC, `test_disk_monitor.ps1` Test 94, `test_kill_high_cpu.ps1` Test 7), then added verifier-derived failure/array probes and verified GREEN (`368/0`, `287/0`, `84/0`, `18/0`), `PSScriptAnalyzer` clean, `shellcheck -x` clean on `disk_monitor.sh`, and independent verifier probes in `/tmp/verify-116-9a.SKQbsq` (0 blockers; cleaned). Merged as `PR #134` (`1b64687`), post-merge `main` CI green (`48472685927`, `48472685748`).
- **Risk:** `Risk: item 3 (JSON/CSV output format across modules 1 and 7-PS)`

### L11 — 2026-12-09 · Issue #116 (T9 · PR 9b/4) — Module 3 Structured Output Escaping
- **Changes (9b):** Added `json_escape`/`csv_escape`/`emit_structured_output` in `db_backup.sh` and `ConvertTo-CsvField`/`Write-StructuredOutput` (`ConvertTo-Json`) in `db_backup.ps1` across dry-run, dump failure, compression failure, and completion outputs; redirected `Write-ErrorLine` in `db_backup.ps1` to stderr so failed `-Json`/`-Csv` runs emit unpolluted stdout.
- **Verification:** Observed RED (`test_db_backup.sh` Test 19b/19d, `test_db_backup.ps1` Tricky -Json/-Csv and Test 20e/20h), then GREEN (`107/0` sh, `43/0` ps1), `shellcheck -x` clean, `PSScriptAnalyzer` clean on `db_backup.ps1`, and independent verifier + Blocker 1 recheck in `/tmp/verify-116-9b-recheck.hK8jnT` (`14/14` passed, 0 blockers; cleaned). Merged as `PR #135` (`c70b330`), post-merge `main` CI green (`48474593907`).
- **Risk:** `Risk: item 3 (JSON/CSV output format in module 3)`

### L12 — 2026-12-09 · Issue #116 (T9 · PR 9c/4) — Module 4 Structured Output Escaping
- **Changes (9c):** Added `json_escape`/`csv_escape`/`emit_structured_output` in `service_monitor.sh` and `ConvertTo-CsvField`/`Write-StructuredOutput` (`ConvertTo-Json`) in `service_monitor.ps1` across all 5 outcome paths (`dry-run` running, `running`, `dry-run` down, `restarted`, `failed`), plus cross-platform shimmed `-Json`/`-Csv` dry-run and failure tests.
- **Verification:** Because `valid_service_name`/`Test-ValidServiceName` restrict names to `[a-zA-Z0-9_.@-]+` / `[a-zA-Z0-9_.-]+`, direct tricky-character RED was N/A on the CLI; added shimmed cross-platform `-Json`/`-Csv` outcome (`running`, `restarted`, `failed` exit 2) and tricky valid-name regression tests (`test_service_monitor.sh` `86/0`, `test_service_monitor.ps1` `21/0`), verified `shellcheck -x` and `PSScriptAnalyzer` clean, and independent verifier in `/tmp/verify-116-9c.V5pm7k` (`295/0` Bash + `262/0` PS probes, 0 blockers; cleaned).
- **Risk:** `Risk: item 3 (JSON/CSV output format in module 4)`

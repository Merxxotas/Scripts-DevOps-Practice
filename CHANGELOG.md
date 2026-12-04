# Changelog

All notable changes to this repository are documented here.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project
adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

> **v1.0.0** was tagged on 2026-10-29 ("all 11 modules shipped"). Entries stay grouped by date; a tag
> on `main` marks a repository release. See [Versioning](#versioning) for the convention going forward.

---

## [Unreleased]

### Added

- **Production readiness checklists** provide module-specific deployment checks in all 11
  module READMEs; they do not certify production readiness.

- **GitHub Wiki synchronization** copies Markdown pages from `main` to the Wiki through a
  dedicated workflow; configure the required Wiki write token as described in `CONTRIBUTING.md`.

- **EventOps development stack** runs EventOps-Go, Prometheus and Grafana with Docker Compose;
  host interfaces bind to loopback and the metrics listener stays inside the Compose network.

- **EventOps-Go** exposes bounded Prometheus webhook and executor counters and histograms
  at `127.0.0.1:9090/metrics`. `start --metrics-address HOST:PORT` overrides the bind.
  A metrics bind failure is logged without stopping webhook or file monitoring.

## [2.0.0] - 2026-11-27

Repository release since v1.0.0: breaking EventOps webhook authentication and safer cleanup,
rotation and deployment behavior; JSON/CSV output, lab isolation, tests and CI updates. See the
[release notes](release-notes/v2.0.0.md) and the
[full comparison](https://github.com/Merxxotas/Scripts-DevOps-Practice/compare/v1.0.0...v2.0.0).

The detailed entries below retain their historical grouping. They include both changes delivered
since v1.0.0 and entries already present in that tag; they are not all new in v2.0.0. The
historical v1.1 label describes post-v1.0.0 work, not a separate released tag.

### Historical entries (mixed release dates)

### Added

- **`11-Scheduling-And-Automation` — chunked webhook bodies are verified correctly, and the rejected-body
  verdicts are split.** A sender that omits `Content-Length` and uses `Transfer-Encoding: chunked`
  (GitHub does so once a payload outgrows its buffer) was signed over an empty body by the Python
  daemon and rejected with `401`; the Go daemon already handled it, so the two implementations disagreed
  on the same request. Python now decodes RFC 7230 chunked framing (stdlib only, no new dependency) and
  takes the HMAC over the payload exactly as received. Both implementations now answer `413` for a body
  over the 1 MB cap and a generic `401` for malformed or truncated framing — corrupted bytes never reach
  the rule engine — and the signature-before-rule-matching order is pinned by test on both sides. Suites:
  Python 55 tests (raw-socket chunked + malformed framing + cap boundaries), Go raw-socket suite added.
  LAB1 stopped writing the shared secret world-readable (`umask 077` + `chmod 600`, plus a cleanup step).

- **`9-Automated-Git-Deployment` — verified backup gates the deploy, automatic rollback on pull
  failure, and the repo URL is no longer decorative.** Pre-deploy backups must now be created AND
  verified before any fetch/pull (Bash `gzip -t`; PowerShell .NET `ZipArchive`, entry-by-entry —
  same file set, SHA-256 per entry against the source tree); failure aborts with exit 2 and the
  app is untouched. On pull failure the tree is automatically restored to the pre-deploy revision
  (`git reset --hard`; `--no-rollback` / `-NoRollback` disables); rollback never triggers on
  post-deploy (npm/service) failures, which are recorded but non-fatal. An explicitly passed
  `-r/--repo-url` / `-RepoUrl` is verified against the configured `origin` using a normalized
  comparison (lowercase host+path, credentials stripped, `git@host:path` ≡ `https://host/path`,
  trailing `/` and `.git` ignored); mismatch — or no `origin` — exits 1 before any side effect.
  Unset, output reports the real `origin` (credentials scrubbed) instead of a seed placeholder.
  Non-repo app dirs exit 1 with a clear message instead of a cryptic exit 2. JSON/CSV `result`
  gains the additive value `rolled-back`; human summary and audit log report the rollback. Docs,
  labs (LAB1/LAB3) and wiki updated; PowerShell suite rewritten against real hermetic git
  repositories (host git config isolated via `GIT_CONFIG_NOSYSTEM`/`GIT_CONFIG_GLOBAL`), 41 tests;
  Bash suite 59 tests; both lint legs clean.

- **`AGENTS.md`** — the router for the repository: what it is, the module contract, branching and
  commit conventions, the CI model, the code standards baseline, a navigation map, and the known
  state and gotchas.
- **`MODULES.md`** — inventory and status of all 11 modules, the seed-to-shipped remediation
  checklist, and the recommended build order.
- **`SECURITY.md`** — supported versions, private vulnerability reporting, response targets, a
  precise in-scope / out-of-scope definition, and security guidance for users and contributors.
- **`CONTRIBUTING.md`** — the contributor-facing workflow: ODD process, branching, commit format,
  testing rules, module contract, and a pull request checklist.
- **`CODE_OF_CONDUCT.md`** — Contributor Covenant 2.1, adapted.
- **`SUPPORT.md`** — support channels, scope of support, and the environment details worth
  attaching to a bug report.
- **`CHANGELOG.md`** — this file.
- **`.github/PULL_REQUEST_TEMPLATE.md`** — verification, documentation, and risk checklist.
- **`.github/ISSUE_TEMPLATE/bug_report.md`** and **`.github/ISSUE_TEMPLATE/feature_request.md`** —
  structured reporting paths.
- **`odd/METHODOLOGY.md`** — the expanded ODD protocol for this repository: the seven phases with
  their local rules, the ODD-versus-SDD relationship, the feature-document format, task sizing,
  the test-first policy and the delegation triggers. Moved out of `AGENTS.md` so that file can stay
  within a readable size while remaining the entry point.
- **`5-CPU-and-Memory-Usage-Monitor/sync-stage3.sh`** — mirrors Stage 2's shared files
  (`pyproject.toml`, `src/system_monitor/`, `tests/`) into Stage 3 so the two stages stay
  byte-identical without manual copying. `--check` verifies presence, file type, and content;
  the new `Stage 2/3 parity` job in `.github/workflows/ci-cpu-monitor.yml` fails the pipeline on
  drift and ShellCheck now covers the script alongside the Stage 1 Bash gate. The mirror fails
  closed on symlinked stage directories and shared paths (a symlinked `Stage3-Containerization`
  would otherwise relocate the deletions outside the repository) and replaces — never merges —
  shared paths. Regression coverage: `tests/test_sync_stage3.sh` (15 checks), wired into the
  Bash CI matrix.

### Changed

- **Methodology: Spec-Driven Development → Organic Driven Development (ODD).** The repo now runs the
  gentle-ai ODD protocol — authorize, explore, resolve uncertainty, classify, track, implement task
  by task, close — with a mandatory `Risk:` line on every code change. Module artifacts
  (`SPECS.md`, `ROADMAP.md`, `CODESTYLE.md`, `README.md`, `docs/`) remain mandatory; they are now
  produced *by* the ODD flow rather than written entirely up front. See
  [`AGENTS.md` §2](AGENTS.md).

- **`AGENTS.md` reduced from 551 to 300 lines, and rebuilt as a router instead of a second copy of
  everything.** The file was duplicating two other sources — it restated the contributor workflow
  already in `CONTRIBUTING.md`, and restated the ODD protocol already installed with the agent
  harness — so three copies of the same facts could drift apart. It now holds only the
  agent-facing invariants, the module contract, the CI model, the known gotchas and a navigation
  map, and points at the single home of every other fact.

  Every section number (`§1`–`§10`, `§2.1`–`§2.10`, `§5.1`, `§5.2`) and every block quoted
  verbatim as a specification in the archived `module-5-capstone-shipment.md` task record were preserved, so no
  cross-reference in the repository broke.

- **`CONTRIBUTING.md` §Code Standards is now the full shared baseline** — language and naming
  conventions, log levels, commenting and docstring rules, shell specifics, and the security
  rules. It previously deferred to `AGENTS.md` §7 for detail that `AGENTS.md` no longer carried,
  which had left those rules with no home; the direction is now one-way: `AGENTS.md` §7 holds the
  must-know summary and points here for the rest.

### Fixed

- **Database Backup Lab 1 — isolated backup and dry-run walkthrough.** The Bash lab uses fake
  MySQL and PostgreSQL clients in a private directory and verifies that the dry run leaves
  backup fixtures unchanged.

- **Database Backup Lab 2 — isolated exit-code and retention walkthrough.** The Bash lab now uses
  a private temporary directory and a fake client in a child shell. It checks exit codes, archive
  pruning, and audit records without accessing a database or existing backups.

- **Log Cleanup — incomplete scans no longer process files.** Bash and PowerShell now exit `2`
  before previewing or deleting any candidate when enumeration fails. The error goes to stderr
  and the optional audit log, with no partial report. Bash stages paths in a private, unlinked
  spool outside the target tree instead of holding the full listing in memory.

- **Automated Git Deployment — PowerShell backups silently skipped dotfiles.** `Compress-Archive
  -Path "$AppDir\*"` resolves like a default (non-`-Force`) enumeration, so hidden files such as
  `.env` (typically gitignored and deploy-critical) were never archived — and on PowerShell 7 for
  Unix, `Compress-Archive` cannot archive hidden files at all (verified 2026-11-06: "Could not
  find item …/.env" even with `-LiteralPath`). The backup now uses `.NET
  System.IO.Compression.ZipArchive` and covers the whole tree including dotfiles; empty app
  directories produce a valid empty archive (parity with GNU tar). Archives are verified
  entry-by-entry before any fetch.
- **Automated Git Deployment — a failed backup no longer lets the deploy proceed.** Previously a
  backup failure incremented the error counter and the run continued to fetch/pull/post-deploy
  with no safety net. The backup is now created AND verified before any mutation; on failure the
  run aborts with exit 2 (`Deploy aborted: backup failed.`), nothing fetches, pulls or restarts.
- **Log Cleanup (`2-Log-Cleanup-Script-(Delete-Files-Older-Than-X-Days)`) — safety guardrails now
  fail closed.** When a file's modification time or size cannot be determined by any source
  (`stat` GNU/BSD, `date`, `wc`), the file is skipped, logged as `UNINSPECTABLE` and counted in a new
  `uninspectable` metric (surfaced in the summary, the JSON output and the audit log); the process
  exits with code `2`. It is no longer treated as "ancient" and deleted on metadata failure.
- **Log Cleanup — retention and size arguments are now validated strictly.** `-t 0` is rejected on
  both implementations (Bash required ≥ 1; PowerShell `[ValidateRange]` now starts at 1); the `-m`
  minimum-size regex no longer accepts values such as `1a5` (the decimal separator is escaped).
- **Log Cleanup — the protected-path guard is two-tier and covers subtrees.** System-owned trees
  (`/etc`, `/usr`, `/bin`, `/sbin`, `/boot`, `/root`, `/sys`, `/dev`, `/proc`, `/private/etc`,
  `C:\Windows`) refuse the root and everything under it, on both the given path and its resolved real
  path; exact-match roots (`/`, `/var`, `/var/log`, `/tmp`, `/home`, `C:\`, `C:\Program Files`,
  `C:\ProgramData`, `C:\Users`, and the current user's profile root) keep their children usable
  (`/var/log/myapp`, `C:\Logs\App`). The blacklists are now
  identical across Bash and PowerShell, `/var/log` is protected per SPECS §5.1, and the user's home /
  profile root is refused.
- **Log Cleanup — pre-flight writability probe.** Deletion runs are refused with exit code `1` when a
  hidden probe file cannot be created in the target directory, instead of failing file-by-file (spec
  §5.2). Dry-run mode never probes.
- **Log Cleanup — the PowerShell suite no longer hard-codes a passing assertion** (`Assert-Equal
  -Expected 1 -Actual 1`); guardrail tests were extended for subtree protection and `Days = 0`, and the
  Bash suite now uses a `mktemp -d` sandbox with a `trap`-based cleanup.
- **Dependabot — module 5 pip updates are now grouped across both stages.** The two `pip` entries
  (`Stage2-Python-Unified` and `Stage3-Containerization`) were proposed as separate pull requests, so a
  bump could land on one stage and fail the `Stage 2/3 parity` job. They now share one `directories`
  entry with a `python-deps` group (`group-by: dependency-name`), so both mirrored `pyproject.toml`
  files move together — this groups the `click` 8.5.0 → 8.5.1 and `ruff` 0.17.3 → 0.17.4 bumps. PR #70
  (supersedes #66–#69).

### Security

- **EventOps (`11-Scheduling-And-Automation`) — the webhook trigger now requires authentication and
  refuses to listen anonymously.** Both implementations (Python `EventOps/` and Go `EventOps-Go/`)
  previously accepted unauthenticated POSTs on `0.0.0.0:8080` and executed shell actions from
  `rules.json` — reachability of the port was equivalent to unauthenticated remote code execution,
  despite documentation framing GitHub Actions as the primary caller. The listener now verifies
  `X-Hub-Signature-256` (HMAC-SHA256 of the raw body, constant-time comparison) keyed by the
  `EVENTOPS_WEBHOOK_SECRET` environment variable; without the secret the daemon refuses to start the
  webhook listener (fail-closed). The default bind address is now `127.0.0.1` (pass `--host 0.0.0.0`
  only behind a firewall or reverse proxy), request bodies are capped at 1 MB, socket reads time out
  after 30 seconds, and actions executed by the executor are killed after 300 seconds
  (`subprocess.run(timeout=…)` / `exec.CommandContext`). Both implementations stay in parity; tests
  were extended to cover missing/invalid/tampered/wrong-secret signatures, fail-closed startup and the
  executor timeout. Documentation (SPECS, README, LAB1, scenarios, wiki) now documents the signature
  flow.
- **EventOps — the Python webhook handler no longer stores `rule_engine` as a class attribute** shared
  process-wide; configuration now travels on the server instance, so concurrent server instances and
  test cases cannot overwrite each other's configuration.

---

## 2026-10-29/30 — v1.1: JSON/CSV output for the script modules

**Every script-based module gains machine-readable output.** A global convention now applies across
Bash and PowerShell: `--json`/`--csv` (Bash) and `-Json`/`-Csv` (PowerShell), mutually exclusive;
passing both is a configuration error (exit 1). The flags are available in modules **1** (Disk Usage),
**2** (Log Cleanup), **3** (Database Backup), **4** (Service Monitor), **6** (Website Availability),
**7** (Kill High-CPU), **8** (Log Rotation), **9** (Git Deployment) and **10** (Kubernetes Pod
Monitor). Module 5 already supported the convention, and module 11 (EventOps) is a daemon and is not
applicable.

- Emitted objects are additive only — no existing field, flag or exit code changed.
- PowerShell and Bash emit the same key names for the shared module contracts.
- Documentation claims of "no `--json`/`--csv` output" were removed from the module gap lists and
  specs to match the implementation.

Pull requests: #15 (module 6), #16 (module 10), #17 (module 4), #18 (module 8), #19 (module 2),
#20 (module 3), #21 (module 1), #22 (modules 7 and 9).

---

## 2026-10-22 — Disk Usage Monitoring module: universal transport

**Module 1 — Disk Usage Monitoring with Email Alert** gains a transport that works on any Linux
distribution or Windows version, a minimal configuration file and a `--doctor` command. The `mail`
transport keeps working exactly as before; the new `http` transport is one request with a body to
a URL, so every HTTP notification service is covered without provider-specific code.

### Added

- **The `http` transport** — `--notify http` sends the alert as a request with a body to any URL,
  with `--url`, `--body-template`, `--header` and `--timeout`, and the method from the
  configuration file. The body template supports `{subject}`, `{body}`, `{partition}`, `{usage}`,
  `{threshold}`, `{recipient}`, `{host}` and `{timestamp}`, so a JSON template speaks to Telegram,
  Discord and Slack. The client is an external command, resolved as `--http-command` →
  `DISK_MONITOR_HTTP_COMMAND` → `curl`, so the same client is used on every platform.
- **The configuration file** — a minimal `key = value` format with 13 keys and no parser library,
  because a minimal Linux image has no `jq` or TOML library and Windows PowerShell has no TOML
  parser. The path resolves as `--config` → `DISK_MONITOR_CONFIG` → `./.diskmonitor.conf` →
  `~/.config/disk-monitor/config`, and every setting resolves as flag → `DISK_MONITOR_*`
  environment variable → file → built-in default.
- **`--doctor`** — reports the resolved configuration and where each value came from, whether the
  measurement command and the transport client resolve, and whether the recipient or endpoint is
  set. It measures nothing and sends nothing. Exit `0` when the tool is ready and `1` when
  something is missing, with a one-line remedy for the platform it was found on.
- **A parity test** — each suite reads the other implementation as a source file and compares the
  flags, the `DISK_MONITOR_*` names and the configuration keys as set equality in both directions,
  so a flag added on one side and forgotten on the other fails both suites.

### Changed

- **The transport set is `none`, `mail` and `http`.** `mail` is unchanged, and any other value,
  including `smtp`, exits `1` with a refusal that names the three supported transports.
- **A header value is never printed and never written to the audit log**, because a header may
  carry a bearer token. `.diskmonitor.conf` is git-ignored for the same reason.
- **The exit codes keep their meaning** — `0` success, `1` configuration or safety violation, `2`
  partial failure. A missing endpoint, a missing HTTP client, an unreadable configuration file and
  a malformed value exit `1`; an attempted request that fails exits `2`.
- **`MODULES.md` and the root `README.md`** — module 1 now describes both transports, the observed
  Bash test count and the six-job CI matrix.

### Fixed

- **The PowerShell help omitted `http`.** The comment-based help offered `none` and `mail`, so
  `Get-Help` on Windows described a transport set without the new backend. The parity test caught
  it, and the help now lists all three.
- **The doctor called a readable file private.** The host prints a mode without its leading
  zeros, so a file whose owner has no permission lost the digit the classifier assumed, and a
  file the group and the others could read was reported as private. The mode is now read from
  the right, whatever its length.
- **The remedy of the doctor broke on a path that holds a quote**, which made the command the
  reader pastes unusable. The path is quoted for the shell of the platform, and the Windows
  remedy removes the explicit `Everyone` grant that caused the warning instead of leaving it in
  place. The read-access remedy of both the doctor and a run carried the same defect in a second
  place, and its run-path copy ended with the period of the sentence, which the reader would have
  pasted as part of the path; both are quoted now and the command ends the line.
- **An unreadable configuration file killed the run with a shell error** instead of a typed
  configuration error, and the doctor — the command whose job is to name that problem — never
  ran. An existing file this account cannot read is now a problem for the doctor and exit `1`
  for a run.
- **The parity extractors tripped the ShellCheck gate.** A literal `$` in a single-quoted `sed`
  program is reported as SC2016, so the lint job of the Bash half failed; the anchor now spells
  the `$` as a bracket expression.

### Verification

- **Bash suite, local** — 277 assertions passed, 0 failed.
- **PowerShell suite and both lint gates** — CI-only on the development machine, which has neither
  `pwsh` nor `shellcheck`; the workflow runs the PowerShell suite on `windows-2022` and
  `ubuntu-24.04`, and runs ShellCheck and PSScriptAnalyzer on the implementation and its suite.

---

## 2026-10-21 — Disk Usage Monitoring module

**Module 1 — Disk Usage Monitoring with Email Alert** goes from a seed script pair to a fully
shipped module: a threshold monitor that measures one mounted filesystem and hands an alert to the
mail agent the host already provides. It holds no credentials and opens no socket of its own, and
it is the template the remaining seven seed modules will be converted to.

### Added — the module

- **`1-Disk-Usage-Monitoring-with-Email-Alert/`** — the whole module, tracked for the first time.
  A Bash implementation and a PowerShell 7 implementation of one contract: the same flags, the
  same defaults, the same validation, the same exit codes and the same messages.
- **`disk_monitor.sh`** and **`disk_monitor.ps1`** — the two implementations. The Bash side takes
  `-p, --partition`, `-t, --threshold`, `-n, --dry-run`, `--notify`, `--to`, `--mail-command`,
  `-l, --log-file`, `-v, --verbose` and `-h, --help`; the PowerShell side takes `-Partition`,
  `-Threshold`, `-DryRun`, `-Notify`, `-To`, `-MailCommand`, `-LogFile`, `-Verbose` and `-Help`.
- **Exit-code contract** — `0` success, `1` configuration or safety error, `2` partial failure.
  Crossing the threshold is not a failure: the alert is the product, so the run still exits `0`.
- **A credential-free notification transport** — the alert is composed and handed to the host's
  mail agent as `<mail-command> -s <subject> <recipient>`, with the body on stdin. The agent is
  resolved from `--mail-command`, then `DISK_MONITOR_MAIL_COMMAND`, then the platform default
  candidates (`mail`, then `msmtp`), and the whole alerting path is validated before the disk is
  measured.
- **Guardrails** — a dry-run mode that reports the pending alert and hands nothing to the mail
  agent, and a `--notify none` backend that suppresses the hand-off entirely and needs no
  recipient.
- **An ISO-8601 audit log** — `--log-file` appends one line per run recording the usage, where the
  number came from (`measured` or `overridden`) and the threshold it was compared against.
- **`tests/test_disk_monitor.sh`** and **`tests/test_disk_monitor.ps1`** — 25 scenarios and 55
  assertions per implementation, mirrored one for one so both sides are held to the same contract.
  The measurement command and the mail agent are stubbed, so the suite never depends on the host's
  real disk layout and never sends a real email.
- **`docs/ARCHITECTURE_COMPARISON.md`** — the two implementations side by side, where they must
  agree and where the platform requires them to differ.
- **`docs/SCENARIOS.md`** — the operational failure modes and their exit codes.
- **`docs/labs/LAB1…LAB3.md`** — three hands-on labs.
- **`SPECS.md`**, **`ROADMAP.md`**, **`CODESTYLE.md`** and a complete `README.md` — the module
  contract, satisfied.

### Added — CI

- **`.github/workflows/ci-disk-monitor.yml`** — path-filtered to the module folder, four jobs:
  ShellCheck on the Bash script and its suite, the Bash suite on `ubuntu-24.04` and `macos-14`,
  PSScriptAnalyzer on the PowerShell script and its suite, and the PowerShell suite on
  `windows-2022` and `ubuntu-24.04`.

### Fixed

- **The Bash script could not execute at all.** It carried CRLF line endings, so the shebang read
  `/bin/bash^M` and every invocation exited 126. The module had never been in git, so nobody had
  ever run the file.
- **The Bash side read the capacity from column 5 of `df -h`.** That is the macOS column-layout
  trap that broke module 5. It now reads the fixed fifth field of the POSIX `df -P` layout.
- **The capacity was read from the second-to-last field of `df -P`.** That is only correct while
  the mount point is a single word, because the field is split on whitespace. Both sides now read
  field five, and a regression test drives a stub whose mount point contains a space.
- **The PowerShell side never sent anything.** The `Send-MailMessage` call was commented out, so
  it printed "prepared" and stopped, while the Bash side sent for real.
- **`Get-WmiObject` was removed in PowerShell 7**, but the file declared `#Requires -Version 7.0`,
  so its fallback path was dead on the version it targeted. The Windows path now uses
  `Get-CimInstance Win32_LogicalDisk`, with the POSIX path as the primary one.
- **`-MailCommand` was silently discarded.** PowerShell variables are case-insensitive, so the
  local `$mailCommand` shadowed the `$MailCommand` parameter and only the environment variable
  worked. The local is renamed, and the same shadowing is removed from the measurement command.
- **The PowerShell harness reported assertions it never ran.** Under strict mode a mandatory
  string parameter rejects an empty value, so an assertion against empty output raised a binding
  error that was printed and skipped. The assertions accept empty values now, and an erroring
  assertion fails the run instead of disappearing from the summary.
- **The Bash harness created the mail-capture file itself**, so "the mail agent was never
  invoked" could never be asserted by the file's absence. The assertion now checks the capture's
  contents.
- **The PowerShell suite failed PSScriptAnalyzer** — two unapproved verbs, two plural nouns, and
  shared counters held in global variables. The verbs are approved, the nouns are singular, and
  the shared state lives in the script scope.
- **The seed had no CLI parser, no guardrails, no dry-run, no exit-code contract and no tests.**
  All of it is new.

### Changed

- **`MODULES.md` and `README.md`** — module 1 is marked shipped, the seed group is now seven
  modules, and the build order starts at module 3.

### Verification

- **Bash suite, local** — 55 assertions, 55 passed, 0 failed.
- **PowerShell suite and the two lint gates** — CI-only on the development machine, which has
  neither `pwsh` nor `shellcheck`; the pipeline runs the PowerShell suite on Windows and on
  Ubuntu.

### Known gaps

Recorded rather than hidden: one partition per invocation, no `--json` or `--csv` output and no
direct SMTP or webhook transport are deliberate v1 non-goals; the audit write is best-effort, so
on a full disk the audit line may be the thing that cannot be written; and the CI matrix is
x86-only, so there is no ARM64 runner yet.

### Documentation — knowledge base

- **`wiki/13-Disk-Monitor-Overview.md`**, **`wiki/14-Disk-Monitor-Bash-vs-PowerShell.md`** and
  **`wiki/15-Disk-Monitor-Scenarios-and-Labs.md`**, with the sidebar, the home page and
  `wiki/01-Monorepo-Architecture.md` updated.

---

## 2026-10-27 — Automated Database Backup module

**Module 3 — Automated Database Backup with Timestamp** goes from a seed script pair to a fully
shipped module: a cross-platform backup utility that runs a dump, compresses the result, stores
it in a backup directory, and prunes backups older than a retention window. Supports MySQL and
PostgreSQL. Full Bash + PowerShell parity.

### Added — the module

- **`3-Automated-Database-Backup-with-Timestamp/`** — the whole module, tracked for the first
  time. A Bash implementation and a PowerShell implementation of one contract.
- **`db_backup.sh`** and **`db_backup.ps1`** — the two implementations, with CLI flags `-t/--db-type`,
  `-n/--db-name`, `-u/--db-user`, `--db-password`, `-d/--backup-dir`, `-r/--retention-days`,
  `-c/--compress`, `--no-compress`, `--dry-run`, `-l/--log-file`, `-v/--verbose`, `-h/--help`.
- **Exit-code contract** — `0` success, `1` configuration/safety violation, `2` partial failure.
- **Credential safety** — password from `--db-password` or `DB_BACKUP_PASSWORD`, passed via
  `MYSQL_PWD` / `PGPASSWORD`, never echoed or logged.
- **Safety guardrails** — path blacklist for system directories, creatable/writable backup dir,
  dry-run mode, standardized exit codes.
- **Compression** — gzip on Bash, zip on PowerShell; raw `.sql` removed after success.
- **Retention pruning** — deletes backups older than N days by mtime; best-effort per file.
- **ISO-8601 audit log** — `--log-file` appends one line per run.
- **`tests/test_db_backup.sh`** (26 tests) and **`tests/test_db_backup.ps1`** (31 tests, incl.
  parity proof). Stubs `mysqldump`/`pg_dump` on `PATH`; no real database required.
- **`SPECS.md`**, **`ROADMAP.md`**, **`CODESTYLE.md`**, **`README.md`**.
- **`docs/ARCHITECTURE_COMPARISON.md`**, **`docs/SCENARIOS.md`**, **`docs/labs/LAB1-3.md`**.

### Added — CI

- **`.github/workflows/ci-database-backup.yml`** — path-filtered, multi-OS matrix.

### Added — knowledge base

- **`wiki/16-Database-Backup-Overview.md`**, **`wiki/17-Database-Backup-Bash-vs-PowerShell.md`**,
  **`wiki/18-Database-Backup-Scenarios-and-Labs.md`**, with the sidebar, the home page and
  `wiki/01-Monorepo-Architecture.md` updated.

### Changed

- **`MODULES.md`**, **`README.md`**, **`AGENTS.md`** — module 3 marked shipped; seed group now six
  modules.

### Verification

- **Bash suite, local** — 26 tests, 0 failures.
- **PowerShell suite** — CI-only (no `pwsh` on the development machine).

### Known gaps

Recorded rather than hidden: no incremental/differential backups, no cloud streaming, no MSSQL,
no encryption of the backup file, no `--json`/`--csv` output. One database per invocation. Audit
write is best-effort.

---

## 2026-10-28 — Automated Git Deployment module

**Module 9 — Automated Git Deployment** goes from a seed script pair to a fully shipped module:
a cross-platform utility that deploys the latest version of an application from a Git repository
with pre-deployment backup, fetch, pull and post-deployment tasks. Full Bash + PowerShell parity.

### Added — the module

- **`9-Automated-Git-Deployment/`** — the whole module, tracked for the first time.
- **`git_deploy.sh`** and **`git_deploy.ps1`** — implementations with flags `-a/--app-dir`,
  `-r/--repo-url`, `-b/--branch`, `--backup-dir`, `--skip-backup`, `--skip-post-deploy`,
  `--service`, `--dry-run`, `--audit-log`, `-v/--verbose`, `-h/--help`.
- **Exit-code contract** — `0` success, `1` configuration/safety violation, `2` partial failure.
- **Safety guardrails** — app/backup dir validation, protected roots, branch name validation.
- **Pre-deploy backup** — tar.gz (Bash) / zip (PowerShell), timestamped.
- **Up-to-date detection**, **pull**, **post-deploy** (npm install, service restart) with skip flags.
- **ISO-8601 audit log** — `--audit-log` appends one line per run.
- **`tests/test_git_deploy.sh`** (23 tests) and **`tests/test_git_deploy.ps1`**. Bash suite stubs
  `git`, `tar`, `npm`, `systemctl`; no real repo touched.
- **`SPECS.md`**, **`ROADMAP.md`**, **`CODESTYLE.md`**, **`README.md`**.
- **`docs/ARCHITECTURE_COMPARISON.md`**, **`docs/SCENARIOS.md`**, **`docs/labs/LAB1-3.md`**.

### Added — CI

- **`.github/workflows/ci-git-deployment.yml`** — path-filtered, multi-OS matrix.

### Added — knowledge base

- **`wiki/28-Git-Deployment-Overview.md`**, **`wiki/29-Git-Deployment-Bash-vs-PowerShell.md`**,
  **`wiki/30-Git-Deployment-Scenarios-and-Labs.md`**, with the sidebar updated.

### Changed

- **`MODULES.md`**, **`README.md`**, **`AGENTS.md`** — module 9 marked shipped; seed group now
  two modules.

### Verification

- **Bash suite, local** — 23 tests, 0 failures.
- **PowerShell suite** — CI-only (no `pwsh` on the development machine).

### Known gaps

Recorded rather than hidden: no rollback, no multi-environment config, no webhook, no
`--json`/`--csv` output, no container orchestration. One app per invocation. Post-deploy
failures recorded but do not abort. Audit write is best-effort.

---

## 2026-10-29 — Kubernetes Pod Monitor and Restart module

**Module 10 — Kubernetes Pod Monitor and Restart** goes from a seed script pair to a fully
shipped module: a cross-platform utility that monitors Kubernetes pods and deletes (restarts)
those whose restart count exceeds a threshold. Full Bash + PowerShell parity.

### Added — the module

- **`10-Kubernetes-Pod-Monitor-and-Restart/`** — the whole module, tracked for the first time.
- **`k8s_monitor.sh`** and **`k8s_monitor.ps1`** — implementations with flags `-n/--namespace`/`-Namespace`,
  `-l/--label`/`-LabelSelector`, `-r/--restart-threshold`/`-RestartThreshold`, `--force`/`-Force`,
  `--dry-run`/`-DryRun`, `--audit-log`/`-AuditLog`, `-v/--verbose`/`-Verbose`, `-h/--help`/`-Help`.
- **Exit-code contract** — `0` success or dry-run, `1` configuration/safety violation (bad input,
  kubectl missing), `2` partial failure (a delete failed).
- **Safety guardrails** — namespace DNS-label validation, non-empty label selector, non-negative
  threshold, kubectl availability check.
- **Dry-run** — lists pods + which would be deleted, no deletion.
- **Metrics** — per pod: name, phase (colored), restarts, action (kept/deleted/failed); summary block.
- **Restart aggregation** — sum across all containers.
- **Graceful by default** — hard delete only with `--force` (`--grace-period=0 --force`).
- **ISO-8601 audit log** — `--audit-log` appends one line per run.
- **`tests/test_k8s_monitor.sh`** (36 tests) and **`tests/test_k8s_monitor.ps1`**. Bash suite stubs
  `kubectl`; no cluster required.
- **`SPECS.md`**, **`ROADMAP.md`**, **`CODESTYLE.md`**, **`README.md`**.
- **`docs/ARCHITECTURE_COMPARISON.md`**, **`docs/SCENARIOS.md`**, **`docs/labs/LAB1-3.md`**.

### Added — CI

- **`.github/workflows/ci-kubernetes-pod-monitor.yml`** — path-filtered, multi-OS matrix.

### Added — knowledge base

- **`wiki/34-Kubernetes-Pod-Monitor-Overview.md`**, **`wiki/35-Kubernetes-Pod-Monitor-Bash-vs-PowerShell.md`**,
  **`wiki/36-Kubernetes-Pod-Monitor-Scenarios-and-Labs.md`**, with the sidebar updated.

### Changed

- **`MODULES.md`**, **`README.md`**, **`AGENTS.md`** — module 10 marked shipped; no seed modules remain.

### Verification

- **Bash suite, local** — 36 tests, 0 failures.
- **PowerShell suite** — CI-only (no `pwsh` on the development machine).

### Known gaps

Recorded rather than hidden: no continuous watch loop, no multi-namespace, no deployment/replicaset
management, no `--json`/`--csv` output. One namespace + selector per invocation. Graceful delete by
default; hard delete only with `--force`. Audit write is best-effort. Requires `kubectl` and cluster
access.

---

## 2026-10-29 — Website Availability (HTTP Health Check) module

**Module 6 — Website Availability (HTTP Health Check)** goes from a seed script pair to a fully
shipped module: a cross-platform HTTP health check reporting status, response time, size and
(opt-in) SSL certificate expiry for a single URL. Full Bash + PowerShell parity.

### Added — the module

- **`6-Website-Availability-(HTTP-Health-Check)/`** — the whole module, tracked for the first time.
- **`health_check.sh`** and **`health_check.ps1`** — implementations with flags `-u/--url`/`-Url`,
  `-t/--timeout`/`-TimeoutSec`, `-e/--expected-code`/`-ExpectedCode`, `--ssl-check`/`-SslCheck`,
  `--dry-run`/`-DryRun`, `--audit-log`/`-AuditLog`, `-v/--verbose`/`-Verbose`, `-h/--help`/`-Help`.
- **Exit-code contract** — `0` healthy or dry-run, `1` configuration/safety violation,
  `2` unhealthy (mismatch or connection failure).
- **Safety guardrails** — URL scheme (http/https), positive-integer timeout, expected code 100-599.
- **Dry-run** — prints target/expected/timeout, no request.
- **Metrics** — status code, response time, response size.
- **SSL expiry** — opt-in `--ssl-check`, best-effort (requires `openssl`).
- **No redirect following** in v1; received status reported as-is.
- **ISO-8601 audit log** — `--audit-log` appends one line per run.
- **`tests/test_health_check.sh`** (38 tests) and **`tests/test_health_check.ps1`**. Bash suite stubs
  `curl`/`openssl`; no network used.
- **`SPECS.md`**, **`ROADMAP.md`**, **`CODESTYLE.md`**, **`README.md`**.
- **`docs/ARCHITECTURE_COMPARISON.md`**, **`docs/SCENARIOS.md`**, **`docs/labs/LAB1-3.md`**.

### Added — CI

- **`.github/workflows/ci-website-availability.yml`** — path-filtered, multi-OS matrix.

### Added — knowledge base

- **`wiki/31-Website-Availability-Overview.md`**, **`wiki/32-Website-Availability-Bash-vs-PowerShell.md`**,
  **`wiki/33-Website-Availability-Scenarios-and-Labs.md`**, with the sidebar updated.

### Changed

- **`MODULES.md`**, **`README.md`**, **`AGENTS.md`** — module 6 marked shipped; seed group now one module.

### Verification

- **Bash suite, local** — 38 tests, 0 failures.
- **PowerShell suite** — CI-only (no `pwsh` on the development machine).

### Known gaps

Recorded rather than hidden: no redirect following, no continuous watch loop, no
`--json`/`--csv` output, no authentication or custom headers, no other HTTP methods. One URL per
invocation. Audit write is best-effort. SSL expiry requires `openssl` (best-effort).

---

## 2026-10-28 — Find and Kill High-CPU Processes module

**Module 7 — Find and Kill High-CPU Processes** goes from a seed script pair to a fully shipped
module: a cross-platform utility that lists processes whose CPU usage exceeds a threshold and,
on confirmation (or automatically), terminates them. Full Bash + PowerShell parity.

### Added — the module

- **`7-Find-and-Kill-High-CPU-Processes/`** — the whole module, tracked for the first time.
- **`kill_high_cpu.sh`** and **`kill_high_cpu.ps1`** — implementations with flags `-t/--threshold`,
  `--auto-kill`/`-AutoKill`, `--force`/`-Force`, `--dry-run`/`-DryRun`, `--audit-log`/`-AuditLog`,
  `-v/--verbose`/`-Verbose`, `-h/--help`/`-Help`.
- **Exit-code contract** — `0` success, `1` configuration/safety violation, `2` partial failure.
- **Safety guardrails** — never targets PID 0/1, self, parent, or kernel threads; validates threshold.
- **Interactive by default** with `--auto-kill` opt-in; force mode for SIGKILL.
- **ISO-8601 audit log** — `--audit-log` appends one line per run.
- **`tests/test_kill_high_cpu.sh`** (22 tests) and **`tests/test_kill_high_cpu.ps1`**. Bash suite
  stubs `ps` and `kill` via fake binaries on `PATH`; no real process is signaled.
- **`SPECS.md`**, **`ROADMAP.md`**, **`CODESTYLE.md`**, **`README.md`**.
- **`docs/ARCHITECTURE_COMPARISON.md`**, **`docs/SCENARIOS.md`**, **`docs/labs/LAB1-3.md`**.

### Added — CI

- **`.github/workflows/ci-kill-high-cpu.yml`** — path-filtered, multi-OS matrix.

### Added — knowledge base

- **`wiki/25-Kill-High-CPU-Overview.md`**, **`wiki/26-Kill-High-CPU-Bash-vs-PowerShell.md`**,
  **`wiki/27-Kill-High-CPU-Scenarios-and-Labs.md`**, with the sidebar updated.

### Changed

- **`MODULES.md`**, **`README.md`**, **`AGENTS.md`** — module 7 marked shipped; seed group now
  three modules.

### Verification

- **Bash suite, local** — 22 tests, 0 failures.
- **PowerShell suite** — CI-only (no `pwsh` on the development machine).

### Known gaps

Recorded rather than hidden: no continuous watch loop, no `--top` limit, no `--json`/`--csv`
output, no process-tree killing, no cgroups/container awareness. One threshold per invocation.
CPU metric differs between platforms (instantaneous vs cumulative). Audit write is best-effort.

---

## 2026-10-28 — Service Monitor and Auto-Restart module

**Module 4 — Service Monitor and Auto-Restart** goes from a seed script pair to a fully shipped
module: a cross-platform utility that checks whether a named service is running and, when it is
down, attempts to restart it up to a configurable number of times with a configurable delay.
Full Bash + PowerShell parity.

### Added — the module

- **`4-Service-Monitor-And-Auto-Restart/`** — the whole module, tracked for the first time. A Bash
  implementation and a PowerShell implementation of one contract.
- **`service_monitor.sh`** and **`service_monitor.ps1`** — the two implementations, with CLI flags
  `-s/--service`, `-r/--max-retries`, `--retry-delay`, `--dry-run`, `--audit-log`,
  `-v/--verbose`, `-h/--help`.
- **Exit-code contract** — `0` success, `1` configuration/safety violation, `2` partial failure.
- **Safety guardrails** — service-name validation, existence check, validates numeric arguments,
  dry-run mode.
- **Notifications** — syslog on Bash, Windows Event Log on PowerShell (best-effort).
- **ISO-8601 audit log** — `--audit-log` appends one line per run.
- **`tests/test_service_monitor.sh`** (20 tests) and **`tests/test_service_monitor.ps1`**. Bash suite
  stubs `systemctl` via a fake binary on `PATH`; no real system services touched.
- **`SPECS.md`**, **`ROADMAP.md`**, **`CODESTYLE.md`**, **`README.md`**.
- **`docs/ARCHITECTURE_COMPARISON.md`**, **`docs/SCENARIOS.md`**, **`docs/labs/LAB1-3.md`**.

### Added — CI

- **`.github/workflows/ci-service-monitor.yml`** — path-filtered, multi-OS matrix.

### Added — knowledge base

- **`wiki/22-Service-Monitor-Overview.md`**, **`wiki/23-Service-Monitor-Bash-vs-PowerShell.md`**,
  **`wiki/24-Service-Monitor-Scenarios-and-Labs.md`**, with the sidebar updated.

### Changed

- **`MODULES.md`**, **`README.md`**, **`AGENTS.md`** — module 4 marked shipped; seed group now
  four modules.

### Verification

- **Bash suite, local** — 20 tests, 0 failures.
- **PowerShell suite** — CI-only (no `pwsh` on the development machine).

### Known gaps

Recorded rather than hidden: no continuous watch loop, no HTTP/TCP health probe, no
dependency-graph restart, no `--json`/`--csv` output, no service enable/disable. One service per
invocation. Audit write is best-effort.

---

## 2026-10-27 — Log Rotation and Compression module

**Module 8 — Log Rotation and Compression** goes from a seed script pair to a fully shipped
module: a cross-platform utility that rotates a single log file when it exceeds a size
threshold, compresses the current log into the first backup slot, truncates the active log, and
prunes backups beyond the retention count. Full Bash + PowerShell parity.

### Added — the module

- **`8-Log-Rotation-and-Compression/`** — the whole module, tracked for the first time. A Bash
  implementation and a PowerShell implementation of one contract.
- **`log_rotate.sh`** and **`log_rotate.ps1`** — the two implementations, with CLI flags
  `-f/--log-file`, `-m/--max-size-mb`, `-c/--backup-count`, `-z/--compress`, `--no-compress`,
  `--force`, `--dry-run`, `--audit-log`, `-v/--verbose`, `-h/--help`.
- **Exit-code contract** — `0` success, `1` configuration/safety violation, `2` partial failure.
- **Safety guardrails** — path blacklist for system directories, requires an existing regular log
  file, validates numeric arguments, dry-run mode.
- **Compression** — gzip on Bash, zip on PowerShell; raw file kept with `--no-compress`.
- **Retention pruning** — shifts backups and removes any index beyond the count; best-effort per file.
- **ISO-8601 audit log** — `--audit-log` appends one line per run.
- **`tests/test_log_rotate.sh`** (33 tests) and **`tests/test_log_rotate.ps1`**. Runs under a temp
  directory; no real system paths touched.
- **`SPECS.md`**, **`ROADMAP.md`**, **`CODESTYLE.md`**, **`README.md`**.
- **`docs/ARCHITECTURE_COMPARISON.md`**, **`docs/SCENARIOS.md`**, **`docs/labs/LAB1-3.md`**.

### Added — CI

- **`.github/workflows/ci-log-rotation.yml`** — path-filtered, multi-OS matrix.

### Added — knowledge base

- **`wiki/19-Log-Rotation-Overview.md`**, **`wiki/20-Log-Rotation-Bash-vs-PowerShell.md`**,
  **`wiki/21-Log-Rotation-Scenarios-and-Labs.md`**, with the sidebar, the home page and
  `wiki/01-Monorepo-Architecture.md` updated.

### Changed

- **`MODULES.md`**, **`README.md`**, **`AGENTS.md`** — module 8 marked shipped; seed group now
  five modules.

### Verification

- **Bash suite, local** — 33 tests, 0 failures.
- **PowerShell suite** — CI-only (no `pwsh` on the development machine).

### Known gaps

Recorded rather than hidden: no time-based or date-stamped rotation, no `copytruncate`/`create`
modes, no post-rotation hook, no compression of already-rotated backups, no `--json`/`--csv`
output. One log file per invocation. Audit write is best-effort.

---

## 2026-10-20 — CPU and Memory Usage Monitor module

**Module 5 — CPU and Memory Usage Monitor** goes from a capstone that existed only on disk to a
fully shipped module: three implementations of the same tool, one shared data contract, a test
suite per platform, and a CI pipeline that actually executes.

### Added — the module

- **`5-CPU-and-Memory-Usage-Monitor/`** — the whole module, tracked for the first time. Four
  stages: native Bash and PowerShell scripts, a unified Python package, a hardened container
  image, and the pipeline documentation.
- **`tests/test_system_monitor.sh`** and **`tests/test_system_monitor.ps1`** — 20 Bash tests and
  18 PowerShell tests, mirroring each other so both native implementations are held to the same
  contract. They cover the flags, the exit codes, the emitted files, the JSON and CSV key names,
  the locale independence and the `-WhatIf` preview.
- **`docs/ARCHITECTURE_COMPARISON.md`** — the three implementations side by side, where they agree
  and where they still differ.
- **`docs/SCENARIOS.md`** — scheduled checks, runaway-process triage, safe process termination,
  and the locale failure mode.
- **`docs/labs/LAB1…LAB3.md`** — three hands-on labs. Every command in them was executed and the
  expected output is the real output.
- **`SPECS.md`**, **`ROADMAP.md`**, **`CODESTYLE.md`** and a complete `README.md` — the module
  contract, satisfied.

### Added — CI

- **`.github/workflows/ci-cpu-monitor.yml`** — path-filtered to the module folder, six jobs:
  ShellCheck and the Bash suite on Linux and macOS, PSScriptAnalyzer and the PowerShell suite on
  Windows and Linux, ruff and pytest for Stage 2 **and** Stage 3 across three operating systems
  and Python 3.9, 3.12 and 3.13, and a container build with a smoke test.

### Fixed

- **`--cpu-threshold` and `--mem-threshold` had no effect at all.** The CLI parsed both flags and
  stored them, but the display exporter never received them and hardcoded 80. They now reach the
  output, with a regression test per flag.
- **The Bash script failed on every run under a comma-decimal locale.** `LC_NUMERIC=es_CO.UTF-8`
  made `printf` reject the values `awk` produced, so a successful run exited 1. The script now pins
  `LC_ALL`, and the test suite runs it under a comma-decimal locale to prove it.
- **The Bash script failed on any host running more than 100 processes.** `head` closed the pipe
  early, `sort` took a SIGPIPE, and `pipefail` turned that into a failed pipeline. The limit now
  lives inside the consumer.
- **The PowerShell script could not run on Linux at all.** The kill log directory came from
  `$env:TEMP`, which only exists on Windows, so `Join-Path` received a null path.
- **The container image had never been buildable.** The builder stage copied only
  `pyproject.toml`, so the package metadata had no `README.md` to point at and hatchling had no
  `src/system_monitor` to build; the install was also editable, resolving the package back to a
  stage the runtime image does not have.
- **The JSON and CSV contracts disagreed between the implementations.** All three now emit the same
  snake_case key names.
- **The two failing tests** — contract drift between the tests and the implementation, not
  production defects.
- **286 lint errors in the Python package** — `ruff check` and `ruff format --check` are clean.
- **Mojibake in the Bash log messages** — the emoji had been double-encoded when the file was
  authored on Windows, so the script printed garbage. The file is plain ASCII now.
- **The PowerShell script now supports `-WhatIf` and `-Confirm`** on the three functions that stop
  and restart processes, while the default still acts immediately without prompting.

### Changed

- **`.gitattributes` added at the repository root.** Line endings are now pinned for every text
  file, implementing the fix AGENTS.md §9 already recommended. Without it, a Windows checkout
  turned the Bash shebangs into CRLF and broke the scripts.
- **`MODULES.md`, `README.md` and `AGENTS.md`** — module 5 is marked shipped, the build order now
  starts at module 1, and the known gaps are recorded rather than hidden.

### Documentation — knowledge base

- **`wiki/10-CPU-Monitor-Overview.md`**, **`wiki/11-CPU-Monitor-Bash-vs-PowerShell.md`** and
  **`wiki/12-CPU-Monitor-Scenarios-and-Labs.md`**, with the sidebar and home page updated.

---

## 2026-08-19 — Log Cleanup module and knowledge base

**Module 2 — Log Cleanup (Delete Files Older Than X Days)** goes from seed script to fully shipped
module. Enterprise Bash and PowerShell implementations with 100% feature parity, a test suite per
platform, and a dedicated CI pipeline.

### Added

- **`cleanup_logs.sh`** — POSIX Bash implementation with `getopts` parsing for `-d`, `-t`, `-p`,
  `-m`, `-r`, `-n`, `-l`, `-v`, `-h`.
- **`cleanup_logs.ps1`** — PowerShell implementation with a typed `[CmdletBinding()]` parameter block:
  `LogDirectory`, `Days`, `Pattern`, `MinSizeMB`, `Recursive`, `DryRun`, `LogFile`.
- **Safety guardrails** — a blacklist that refuses root and critical system paths (`/`, `/etc`,
  `/var`, `C:\`, `C:\Windows`), plus existence and write/delete permission validation.
- **Dry-run simulation** — previews targeted paths and projected reclaimed space without touching
  the filesystem.
- **Space accounting** — byte accumulation rendered as Bytes, KB, MB and GB.
- **Persistent audit logging** — optional ISO-8601 timestamped log of run parameters, per-file
  actions and aggregate metrics.
- **Exit code contract** — `0` success, `1` configuration or safety violation, `2` partial failure.
- **`tests/test_cleanup_logs.sh`** and **`tests/test_cleanup_logs.ps1`** — 12 Bash tests and the
  PowerShell equivalent, covering help, missing arguments, guardrail blocks, dry-run preservation,
  successful deletion, recent-file retention, flat versus recursive scans, and audit log creation.
- **`docs/ARCHITECTURE_COMPARISON.md`** — POSIX byte streams versus .NET object pipelines, with a
  feature matrix and a detailed architecture breakdown.
- **`docs/SCENARIOS.md`** — production scenarios for high-traffic Nginx/Apache servers, Windows
  Server IIS, automated database dump purging, and CI/CD runner artifact pruning.
- **`docs/labs/LAB1…LAB3.md`** — three hands-on labs: basic retention and dry-run preview, recursive
  traversal with size thresholds, and production scheduling with audit logging.

### Added — knowledge base

- **`wiki/`** — ten-page knowledge base: monorepo architecture, EventOps overview, Python versus
  Go comparison, EventOps scenarios and labs, Log Cleanup overview, Bash versus PowerShell
  comparison, Log Cleanup scenarios and labs, CI/CD philosophy, code standards, plus home,
  sidebar and footer.

### Added — CI

- **`.github/workflows/ci-cleanup-logs.yml`** — path-filtered to the module folder. ShellCheck on
  the Bash script and its test suite, the Bash suite on `ubuntu-24.04` and `macos-14`, and the
  PowerShell suite on `windows-2022` and `ubuntu-24.04`.

### Fixed

- **ShellCheck SC2059 warnings** in the Bash implementation.
- **macOS path guardrails** — behaviour that differed between GNU and BSD userland.
- **PowerShell invocation syntax** in the CI workflow.
- **PowerShell cross-platform path nesting** — nested directory handling on non-Windows runners.
- **Flat scan filter** — the flat (non-recursive) mode no longer descends into subdirectories.

### Documentation

- **Module artifacts** — `SPECS.md`, `ROADMAP.md`, `CODESTYLE.md` and a complete `README.md` with
  usage, a full CLI reference, cron and Task Scheduler examples, and a troubleshooting table.

---

## 2026-08-12 — 2026-08-13 — EventOps module

**Module 11 — Scheduling and Automation** introduces the multi-language dimension of the
repository: a Python event-driven automation daemon and its Go port.

### Added — Python (`EventOps/`)

- **Rule engine** — parses, validates and loads `rules.json`.
- **Webhook server trigger** — a built on `http.server`; extracts the URI path, matches it against
  `webhook` rules, executes on a match, and returns `200 OK` with a JSON payload or `404 Not Found`.
- **File watcher trigger** — built on `watchdog`; matches `on_modified` events against `watch_path`
  rules with a 2-second debounce cooldown.
- **Asynchronous executor** — runs actions on a background thread so long-running scripts never
  block a trigger, piping stdout and stderr into the central logger.
- **Centralized logging** — events recorded to `eventops.log` with timestamps and levels.
- **Daemon integration** — `eventops.py` starts both triggers as background threads with graceful
  shutdown on `KeyboardInterrupt`.
- **Tests** — unit and integration coverage for the rule engine, executor, file watcher, webhook
  server and end-to-end event routing.

### Added — Go (`EventOps-Go/`)

- **Go port** of the full architecture — `main.go` plus `pkg/ruleengine`, `pkg/executor`,
  `pkg/triggers` and `pkg/logger`, using `fsnotify` for filesystem monitoring.
- **CLI entry point** and a full unit plus end-to-end integration test suite.

### Added — documentation

- **`docs/SCENARIOS.md`**, **`docs/ARCHITECTURE_COMPARISON.md`** and **three interactive labs** —
  webhook automation, file watcher debouncing, and Go versus Python.
- **`SPECS.md`**, **`ROADMAP.md`**, **`CODESTYLE.md`** and a module `README.md`.

### Added — CI

- **`.github/workflows/ci-eventops.yml`** — `ubuntu-24.04`, `macos-14` and `windows-2022` across
  Python `3.10`, `3.11` and `3.12`. Ruff linting and format check, pytest, and — after the Go port
  — `go vet` and `go test`.

### Fixed

- **Rule engine path casing** — `watch_path` equality preserved the original absolute path casing,
  fixing a Windows comparison failure.
- **Windows path quoting** in end-to-end integration tests.
- **Cross-platform string equality** in the Go executor unit test.
- **Native OS shell redirection** for cross-platform integration tests.
- **Pipe reader race** — the Go executor now waits for pipe readers before calling `cmd.Wait`.
- **Windows file path formatting** for `cmd` redirection, using forward slashes.

### Changed

- **README** — reframed the repository as a multi-language monorepo (Bash, PowerShell, Python, Go)
  rather than a Bash and PowerShell collection.
- **CI triggers** — enabled on `feat/**` and `fix/**` branches, not only `main`.
- **OS versions pinned** — `ubuntu-24.04`, `macos-14`, `windows-2022` instead of floating aliases,
  with the README badge URL corrected.

### Repository initialization

- Initial structure, LICENSE, `.gitignore`, and the EventOps documentation set.

---

## Versioning

- Module versions are tracked independently in each module's own documentation. The EventOps Go
  implementation is currently **v2.0.0**; the Log Cleanup utility is **v1.0.0**.
- The **repository** follows SemVer from the first release tag onward. A tag on `main` marks a
  repository release and this file gains a version heading.
- **v1.0.0** (2026-10-29, "all 11 modules shipped", `0f59d84`) is the first repository tag. Entries stay
  grouped by date; the first tag corresponds to the changes already shipped at that point.

---

## Related

- [`AGENTS.md`](AGENTS.md) · [`MODULES.md`](MODULES.md) · [`CONTRIBUTING.md`](CONTRIBUTING.md)

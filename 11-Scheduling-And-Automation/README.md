# EventOps ⚡
> **Stop waiting for the clock. Start reacting to the system.**

[![Python](https://img.shields.io/badge/Python-3.8%2B-blue.svg)](https://www.python.org/)
[![Go](https://img.shields.io/badge/Go-1.20%2B-00ADD8.svg)](https://go.dev/)
[![CI/CD](https://github.com/Merxxotas/Scripts-DevOps-Practice/actions/workflows/ci-eventops.yml/badge.svg)](https://github.com/Merxxotas/Scripts-DevOps-Practice/actions/workflows/ci-eventops.yml)
[![License](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)

EventOps is a lightweight, cross-platform automation daemon that replaces traditional time-based schedulers (like Cron or Windows Task Scheduler). Instead of running scripts on a rigid timer, EventOps monitors your system and network in real-time, executing shell commands the exact millisecond an event occurs.

EventOps is implemented in both **Python** (`EventOps/`) and **Go** (`EventOps-Go/`).

---

## 📑 Table of Contents
- [Features](#-features)
- [Architecture](#-architecture)
- [Quick Start](#-quick-start)
  - [Running Python Edition](#1-python-edition-eventops)
  - [Running Go Edition](#2-go-edition-eventops-go)
- [Configuration](#-configuration)
  - [Webhook Triggers](#1-webhook-triggers)
  - [File Watcher Triggers](#2-file-watcher-triggers)
- [Documentation & Hands-on Labs](#-documentation--hands-on-labs)
- [Logging & Auditing](#-logging--auditing)
- [CI/CD & GitHub Actions](#-cicd--github-actions)
- [Development Roadmap](#-development-roadmap)

---

## ✨ Features
- **Dual Runtime Support:** Available in Python (`EventOps/`) and compiled Go (`EventOps-Go/`).
- **Event-Driven Execution:** Trigger scripts instantly via incoming HTTP webhooks or filesystem modifications.
- **Cross-Platform:** Works natively on Linux, macOS, and Windows.
- **Zero-Friction Configuration:** Define all your automation rules in a single, human-readable `rules.json` file.
- **Asynchronous & Non-Blocking:** Long-running deployment scripts won't block the daemon from catching new events.
- **Authenticated Webhooks:** Every webhook POST must carry a valid `X-Hub-Signature-256` HMAC-SHA256 signature over the raw body, keyed by `EVENTOPS_WEBHOOK_SECRET` (the same scheme GitHub uses). The daemon refuses to start the listener without it, and binds to `127.0.0.1` by default. Actions executed by the daemon also have a hard timeout (300s) so a runaway script cannot hang the executor forever.
- **Smart Debouncing:** Built-in cooldowns (2.0s) prevent rapid-fire OS file events from triggering script execution storms.
- **CI/CD Integrated:** Tested and validated automatically across Ubuntu, macOS, and Windows matrix environments via GitHub Actions.

---

## 🏗️ Architecture
EventOps runs as a single background daemon that spawns independent listener threads/goroutines:
1. **The Webhook Server:** A lightweight HTTP server listening for POST requests.
2. **The File Watcher:** Uses OS-native APIs (`inotify`, `FSEvents`, `ReadDirectoryChangesW`) via `watchdog` (Python) / `fsnotify` (Go).
3. **The Rule Engine:** Parses your JSON configuration and routes incoming events to the correct action.
4. **The Executor:** Spawns subprocesses to run your shell/bash/powershell scripts and safely captures their output.

---

## 🚀 Quick Start

### 1. Python Edition (`EventOps/`)
```bash
# Install dependencies
pip install -r EventOps/requirements.txt

# The webhook listener refuses to start without a shared HMAC secret.
# Generate one and export it (GitHub: configure the same secret in the repo's webhook settings)
export EVENTOPS_WEBHOOK_SECRET="$(openssl rand -hex 32)"

# Start daemon (binds to 127.0.0.1:8080 by default)
python eventops.py start
```

### 2. Go Edition (`EventOps-Go/`)
```bash
# The webhook listener refuses to start without a shared HMAC secret
export EVENTOPS_WEBHOOK_SECRET="$(openssl rand -hex 32)"

# Run directly with Go
cd EventOps-Go
go run main.go start

# Or build standalone release binary (<10MB)
go build -o eventops main.go
./eventops start
```

*Tip: Press `Ctrl+C` to gracefully shut down either daemon at any time.*

---

## ⚙️ Configuration

All automations are defined in `rules.json`. The syntax is simple and declarative.

### 1. Webhook Triggers
Perfect for integrating with external services like GitHub Actions, Slack, or CI/CD pipelines.

```json
{
  "name": "Production Git Deploy",
  "type": "webhook",
  "endpoint": "/deploy-prod",
  "action": "bash /opt/scripts/deploy.sh"
}
```
**How to trigger** (the daemon verifies `X-Hub-Signature-256`, GitHub-style):
```bash
BODY='{}'
SIG=$(printf '%s' "$BODY" | openssl dgst -sha256 -hmac "$EVENTOPS_WEBHOOK_SECRET" -hex | awk '{print $NF}')
curl -X POST http://localhost:8080/deploy-prod \
  -H "X-Hub-Signature-256: sha256=$SIG" \
  --data "$BODY"
```
Requests without a valid signature are rejected with `401 Unauthorized`.

**Chunked bodies work too.** A sender that omits `Content-Length` and uses `Transfer-Encoding: chunked`
— what GitHub does above its payload threshold, and what `curl -H 'Transfer-Encoding: chunked' --data-binary`
sends — is accepted: the framing is decoded and the signature is verified over the payload itself. Bodies
over 1 MB are rejected with `413`, malformed framing with `401`.

### 2. File Watcher Triggers
Perfect for auto-reloading services when configuration files change, or processing data as soon as a file is downloaded.

```json
{
  "name": "Nginx Auto-Restart",
  "type": "file_change",
  "watch_path": "/etc/nginx/nginx.conf",
  "action": "systemctl restart nginx"
}
```
**How to trigger:** Simply edit and save `/etc/nginx/nginx.conf`. EventOps will instantly restart the service.

---

## 📚 Documentation & Hands-on Labs

Explore the comprehensive `docs/` folder for scenario guides and interactive tutorials:

- 📖 [**Production Scenarios Guide**](docs/SCENARIOS.md): Webhook CI/CD deployments, Nginx config reloads, and cross-platform PowerShell/Bash actions.
- ⚡ [**Python vs Go Architecture Comparison**](docs/ARCHITECTURE_COMPARISON.md): Detailed comparison of concurrency models, RAM usage (~28MB vs ~5MB), and startup times.
- 🧪 [**Lab 1: Webhook Automation & HTTP Triggering**](docs/labs/LAB1_WEBHOOK_AUTOMATION.md): Step-by-step webhook setup and testing lab.
- 🧪 [**Lab 2: File Watcher & Smart Debouncing**](docs/labs/LAB2_FILE_WATCHER_DEBOUNCE.md): Step-by-step filesystem watching and 2.0s debouncing cooldown lab.
- 🧪 [**Lab 3: Benchmarking Python vs Go Daemons**](docs/labs/LAB3_GO_VS_PYTHON.md): Hands-on lab for running both daemons side-by-side and measuring RAM/CPU metrics.

---

## Prometheus metrics (Go edition)

The Go daemon serves `/metrics` on a separate listener at `127.0.0.1:9090`.
Use `--metrics-address HOST:PORT` with `start` to change the bind address.
The webhook address and HMAC authentication are unchanged. If the metrics address cannot be
bound, the error is logged and the webhook server and file watcher continue running.

```bash
cd EventOps-Go
go run . start --metrics-address 127.0.0.1:9090
# From another terminal:
curl http://127.0.0.1:9090/metrics
```

| Metric | Labels | Meaning |
| --- | --- | --- |
| `eventops_webhook_requests_total` | `code`, `method` | Handled webhook requests |
| `eventops_webhook_duration_seconds` | `code`, `method` | Webhook handling histogram |
| `eventops_executor_actions_total` | `outcome` | Completed action attempts |
| `eventops_executor_duration_seconds` | `outcome` | Action duration histogram |

Action outcomes are `success`, `failure`, or `timeout`. Metrics never include rule names,
commands, request paths, bodies, or secrets. They reset when the daemon restarts.
The scrape endpoint has no authentication: keep the loopback default on hosts.
A container deployment may explicitly bind `0.0.0.0:9090` on a private network for Prometheus;
do not publish that port to an untrusted network.

## Local observability stack

Requires Docker with Compose v2.23.1 or newer (inline configuration support).
From this module directory:

```bash
export EVENTOPS_WEBHOOK_SECRET="$(openssl rand -hex 32)"
docker compose -f docker-compose.dev.yml up --build -d
docker compose -f docker-compose.dev.yml ps
# Stop and remove the development containers:
docker compose -f docker-compose.dev.yml down
```

Open Grafana at `http://127.0.0.1:3000` and use Explore with the provisioned
Prometheus data source. Prometheus targets are at `http://127.0.0.1:9091/targets`;
the `eventops` target should be UP. The webhook remains at `127.0.0.1:8080`.
Metrics are reachable only inside the Compose network, not published to the host.

This is a disposable development stack: Grafana has anonymous read-only access,
no persisted dashboards or metrics, and sample rules only echo messages.
Do not use these settings or the development secret in production.

## 📝 Logging & Auditing

Every action EventOps takes—whether it's catching a webhook, detecting a file change, or executing a script—is meticulously recorded in `eventops.log`.

The executor captures both `stdout` (standard output) and `stderr` (errors) from your scripts, meaning you never lose visibility into what your background scripts are doing.

**Example Log Output:**
```text
[2026-08-12 14:30:01] [INFO] [Webhook] Received POST on /deploy-prod
[2026-08-12 14:30:01] [INFO] [Executor] Executing action: bash /opt/scripts/deploy.sh
[2026-08-12 14:30:05] [INFO] [Executor] Action completed successfully.
```

---

## ⚙️ CI/CD & GitHub Actions

EventOps uses **GitHub Actions** to maintain code quality across both Python and Go implementations. Any pull requests or merges to the `main` branch trigger:
- Separate Python and Go jobs on `ubuntu-24.04`, `macos-15`, and `windows-2022`.
  Python runs nine combinations (three OSes × Python 3.10–3.12); Go runs once per OS.
- Python linting (`ruff`), Go vetting (`go vet`), and complete `pytest` & `go test` test suites.
- Minimum aggregate coverage of **70%** for each edition, including all production modules.
  Go coverage includes unit and integration tests and retains the race detector.

Run the coverage gates locally from the corresponding edition directory:

```bash
# EventOps/ (install requirements.txt and requirements-dev.txt first)
uv run pytest

# EventOps-Go/ (Bash, including Git Bash on Windows)
go test -race -v -coverpkg=./... -coverprofile=coverage.out ./...
go tool cover -func=coverage.out | tee coverage-summary.txt
awk '/^total:/ { found=1; if ($3+0 < 70) exit 1 } END { if (!found) exit 1 }' \
  coverage-summary.txt
```

Look for the passing CI/CD badge at the top of the repository to confirm stability!

---

## 🔒 Security Model

EventOps executes the `action` field of each rule as a shell command
(`sh -c` on Unix, `cmd.exe /C` on Windows). **This is intentional:** the
tool is a general-purpose event-to-action bridge, equivalent in trust level
to a crontab or a Makefile.

### Threat model assumptions

- `rules.json` is **trusted configuration**. It must be writable only by
  administrators of the host — the same people who could edit a crontab.
- The **HMAC secret** controls who can *trigger* a rule over the network.
  It does not restrict what a triggered rule may do.
- A world-writable `rules.json` is equivalent to an open remote code
  execution endpoint. Do not deploy EventOps that way.

### Minimum hardening checklist for any real deployment

- [ ] Run the daemon as a **dedicated low-privilege OS user** (not root, not
      your deploy user). Create one with `useradd -r -s /sbin/nologin eventops`.
- [ ] Set `rules.json` permissions to `640`, owned by `root:eventops`.
- [ ] Restrict `watch_path` values to directories the daemon user owns.
- [ ] Do not expose the webhook port to the public internet without a
      reverse proxy that enforces TLS and rate-limiting.
- [ ] Rotate the HMAC secret periodically and store it in a secrets manager
      (Vault, AWS SSM, GitHub Actions secrets), not in a plain `.env` file.

### What this project does not implement (by design)

This is a learning reference, not a production-hardened daemon. The following
are intentionally out of scope and would be required for a production system:

- A command allowlist (only pre-approved binaries may be executed).
- Filesystem sandboxing via seccomp, AppArmor, or a container boundary.
- Per-rule resource limits (CPU, memory, execution time beyond the global
  300-second timeout already implemented in the Go executor).
- Audit logging of every triggered action to an append-only external sink.

---

## 🗺️ Development Roadmap
This project was built using **Spec Driven Development (SDD)**. If you are interested in how the architecture was designed and implemented step-by-step, please refer to the following technical documents:
- `SPECS.md`: Complete technical and architectural specifications.
- `ROADMAP.md`: The phase-by-phase implementation checklist.

## Production readiness

Complete these deployment checks; this checklist is not a production certification.

- [ ] Use a dedicated low-privilege account and administrator-controlled rules.
- [ ] Review actions as trusted shell commands; the blocklist is not a sandbox.
- [ ] Require webhook HMAC authentication and isolate public access behind TLS and rate limits.
- [ ] Keep metrics on loopback or an isolated scrape network; the endpoint has no authentication.
- [ ] Replace development Compose settings before production use and retain external audit records.

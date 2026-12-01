# Audit Remediation — Adversarial Architecture Audit

Branch: `fix/audit-remediation`
Delivery strategy: PR per tier (Critical, High, Medium) — ask before merge.
Audit date: 2026-11-30 · Auditor: el Gentleman (adversarial read-only audit)
Starting score: 3.2 / 5 · Target: ≥ 3.8 / 5

---

## Context

Full audit report saved in Engram (topic: `audit-remediation-plan-2026`).
See session summary for the complete scored breakdown per category.

The audit identified one runner label (`macos-26`) missing from GitHub Actions
across all 11 workflows, committed log files in EventOps-Go packages, absent
`-race` flag in Go CI, and an undocumented RCE-by-design model in EventOps-Go's
executor. High-tier items add coverage gates, port determinism in integration
tests, watch-path validation, and Prometheus instrumentation.

---

## Specs

S1 — All 11 `ci-*.yml` workflows replace `macos-26` with `macos-15` (valid runner).
S2 — `pkg/executor/eventops.log` and `pkg/triggers/eventops.log` are untracked (`git rm --cached`).
S3 — `ci-eventops.yml` adds `-race` to `go test`.
S4 — `integration_test.go` uses `net.Listen("tcp","127.0.0.1:0")` for port allocation.
S5 — `ruleengine.go` adds `validateActionSafety()` blocking known destructive patterns.
S6 — `ruleengine.go` adds `validateWatchPath()` blocking system directories.
S7 — EventOps-Go `README.md` adds an explicit "Security model" section documenting RCE-by-design.
S8 — `ci-eventops.yml` adds coverage gate >= 70% for Go; `pyproject.toml` adds `--cov-fail-under=70`.
S9 — `ci-eventops.yml` separates Python matrix from Go matrix (Go runs 3 times, not 9).
S10 — New `pkg/metrics/metrics.go` with Prometheus counters + histograms for webhook and executor.
S11 — `main.go` exposes `/metrics` endpoint on port 9090.
S12 — New `docker-compose.dev.yml` wiring EventOps-Go + Prometheus + Grafana.
S13 — New `sync-wiki.yml` workflow auto-pushes `wiki/*.md` to the GitHub Wiki on merge to `main`.
S14 — Each module README gains a "Production readiness" checklist section.

---

## Tasks

| ID  | Spec     | Description                                           | Status  | Commit   |
|-----|----------|-------------------------------------------------------|---------|----------|
| T1  | S1       | Replace `macos-26` with `macos-15` in all 11 workflows | done   | a1a0de6  |
| T2  | S2       | Untrack committed log files in pkg/                   | done    | n/a — never tracked |
| T3  | S3       | Add `-race` to `go test` in `ci-eventops.yml`         | done    | eac8af6  |
| T4  | S7       | Add Security Model section to EventOps-Go README      | done    | daf2405  |
| T5  | S5       | Add `validateActionSafety()` to `ruleengine.go`       | done (delivered PR100) | 1a05595; merge07289f6 |
| T6  | S6       | Add `validateWatchPath()` to `ruleengine.go`          | done    | 8eeaba4  |
| T7  | S4       | Dynamic port allocation in `integration_test.go`      | done    | bf92e86  |
| T8  | S8       | Add Go coverage gate >= 70% to CI + pytest equivalent | done | 51e5c0b |
| T9  | S9       | Separate Python and Go matrices in `ci-eventops.yml`  | done | a559657 |
| T10 | S10,S11  | Prometheus metrics package + `/metrics` endpoint      | done (delivered PR102) | df43085, b3e54b2; merge75f6cb1 |
| T11 | S12      | `docker-compose.dev.yml` for local observability      | done (delivered PR103) | 135d0f6; merge858e6b6 |
| T12 | S13      | `sync-wiki.yml` workflow                              | done (delivered PR104) | 2286286; mergec433528 |
| T13 | S14      | "Production readiness" checklists in module READMEs   | delivery in progress | source7fe068d |

---

## Log

### T12 verified remotely; T13 begins

PR104 head228628618900dd8cddfb1dca2deac5848bfbf00c mergedc433528ffd4297603606717e0010b7a8d9218582.
Copilot6136246827 noissues; GitGuardianSUCCESS; native0a0e8f22f2e82e68 approved/consumed.
Parent and independent local YAML/Bash/empty-token checks passed. Remote run46711690147
attempt1 failed exit1 missing secret; attempt2 failed exit128 authentication duringclone.
No copy/push in those failures. Human configured real classic PAT public_repo with30day
expiry December31 and explicitly requested recheck. Attempt3 SUCCESS for exactmergec433528.
Read-only remote Wiki comparison: all39 source Markdown pages match remoteHEAD1b185f9
byte-for-byte. No secret values read. Remote already synchronized; successful run proves
clone/authentication/no-change path, not a new push. T12 delivery verified with this limit.
T13 branch docs/audit-production-readiness from mainc433528, reuse7fe068d only.


### T11 delivery complete; T12 begins

PR103 merged858e6b6b33eae76196a981f20f0753874fa760cc. Finalhead5e00160 CI46698213374
SUCCESS; Copilot6136022067 tracking finding applied and replied. Native95b99
approved/consumed; final assessment already_reviewed. Postmerge46698657675 SUCCESS
for exact858e6b6. Parent and independent live Compose proof passed; teardown complete.
T12 branch ci/audit-wiki-sync starts from this main. Existing5d90e51/cac9818 will
be reused; no prior token metadata denial will be retried and no secrets read.
T13 remains after T12, not included in this delivery.


### L7 — 2026-12-01 · Sequential T11–T13 authorization

"Si, entonces trabajemos según tu recomendación: exclusión local exacta de esos tres archivos y luego T11 → T12 → T13, con un PR por tarea."

"Empecemos a trabajar, Dale."

This supersedes the T10 stop for these three tasks only. Separate focused PRs,
applicable independent/native review, exact-head CI and postmerge verification.
Waits remain capped at five minutes; no secrets reads or automatic advisory fixes.
Three completed local records excluded by exact root-anchored .git/info/exclude
entries; originals retained, shared .gitignore unchanged. Verified git check-ignore.
T11 branch fix/audit-eventops-compose starts at main75f6cb1 and retains local T10
closure071245d as984350b. Reuse existing68c4d8d, do not reimplement.
T12 token setup/remote proof may require human action; do not read token contents.

T11 parent and newly authorized independent live proof PASS on31530bc: Compose
config/up/build/ps/down exit0; Prometheus targetUP, Grafana database/data sourceok,
unsigned webhook401, loopback published ports only, metrics9090 unpublished.
Native review-95b99cf11b8603b3 approved/consumed. R4-001 missingrestart/healthcheck
informational, deferred. PR103 Copilotreview6136022067 on31530bc requested only
tracking-table reconciliation; applied here. Runtime/container files unchanged.
T11 is verified but delivery remains pending merge and exact postmerge CI.
Risk: item5 (Compose/container delivery); item2 (Wiki credential/write boundary).


### T10 delivery complete — PR102

PR102 delivered ONLY S10/S11 on current main; no T11–T13 implementation included.
Headbf0eeb16cc71d5a09f2f1908ccc89c3287afe613: push46689997106 and
PR46690013897 SUCCESS24checks. Copilotreview6135448128 completed for exacthead:
No open issues, no inline suggestions. No quota exception used. Exposure note
acknowledged in comment7317656521: loopback default, explicit private override,
no deployment/port publication, official Prometheus client, passing scrape tests.
Native review-1ba9cea510ad399f APPROVED, acknowledged and consumed.
Independent S10/S11 met:40tests7packages75.1%coverage, vet/race/help pass.
Public differential executor results and HTTP405/401 body outputs match base.
Authorized admin approval bypass used; merge75f6cb1a18721a49dfea1d000e6c0ef46c1221d6.
Postmerge run46691592288 completed SUCCESS for that exact mergecommit, all12jobs.
One review-event wait timed out300s; fresh timeline showed Copilotworkstarted,
next bounded wait received review after65s. No checks failed; no quota inference.
Ruleengine remains identical to mainPR100. Three untracked taskdocs hashes unchanged.
Known globalregistry/count2 and timeoutclassification advisories remain deferred.
STOP after T10 per explicit human instruction. T11 independent Compose proof,
T12 token/remote Wiki proof and T13 delivery require a new human decision.
This local tracking closure commit is not pushed; main retains the reviewed PR content.


### L6 — 2026-12-01 · T10 delivery authorization

"Continuá SOLO con T10 — entrega de métricas Prometheus — después de verificar el CI de #101. Si falla, diagnosticá y resolvé primero lo aplicable."

"Autorizo los commits, push, PR y merge necesarios para T10, incluido bypass administrativo del requisito de aprobación, SOLO si los controles aplicables están correctos. Esto no sustituye consentimiento nativo ni autorizaciones específicas de mantenimiento."

"Cada espera: máximo 5 minutos (antes era 10, pero noté que no toma tanto, entonces probemos con 5 minutos)."

"No leas ni imprimas secretos o credenciales."

"No arregles automáticamente los avisos informativos ya registrados."

"Después de entregar y verificar T10, DETENETE y avisame. No continúes con T11, T12 ni T13 sin una nueva decisión mía."

Resumed context, full observations703/706 and historical task read. Main is
5dd5d88d1446aa609fdb1086f13eae33fb6774f9. Exact postmerge run46539096522
completed SUCCESS (all12 jobs); PR101 delivery is now verified.
T10 delivery branch: fix/audit-eventops-metrics, based on origin/main.
Preserve three pre-existing untracked task documents and main's corrected ruleengine.
Only existing T10 commits73f85b0/b84e9f7 will be integrated. T11–T13 remain deferred.
Earlier quota exceptions do not prove a Copilot response for this new PR.

Integrated without conflicts as df43085/b3e54b2; ruleengine tree identical to base.
Parent and independent Go vet/race suites PASS:40 top-level tests,7 packages,
75.1% coverage (70% gate passed). Public help shows the flag/default.
One differential script compared executor success/failure and webhook GET/unsigned
POST on base and candidate: same result stdout/stderr/exit, HTTP405/401 bodies.
Original implementation RED/GREEN evidence remains in L4; no reimplementation.
Delivery slice includes one cohesive metrics behavior (~330 source/doc lines plus
historical tracking document and dependency sums). Tracking history is retained
for required continuity; no T11–T13 implementation enters this PR.
Risk: item3 (shared webhook/executor instrumentation); item5 (Prometheus dependency).


### Coverage/matrix delivery — PR101 awaiting CI

Human selected continue ONLYT8–T9, stop after verified delivery. Prepared branch
fix/audit-eventops-coverage on main07289f6, cherry-picked51e5c0b/a559657 as
b4ddd9c/a095192. Independent S8/S9 verified: Go76.3%, Python64pass85.13%,
vet/racepass; threshold69.9reject/70accept/missingreject; Python3x3/Go3OS.
Native review-4c54b6e775b4abf0 APPROVED acknowledged consumed.
Published https://github.com/Merxxotas/Scripts-DevOps-Practice/pull/101 head
a09519252b90d75400e7d4d6483622f803f65b7e,122diff lines. HostedCIjob19timeout600.
Copilot explicitly reported insufficient quota; documented exception applied.
Exact-head hosted CI passed25checks. PR101 merged with authorized adminbypass at
5dd5d88d1446aa609fdb1086f13eae33fb6774f9. Human stopped for today and requested
a tomorrow resume prompt. Local watcherjob20 stopped; remote EventOpsrun46539096522
was still in_progress at last read. Do not claim postmerge success yet.
Tomorrow first verify that exact run/commit, then obtain authorization for T10+.
Remainingcuts not authorized to proceed until the human resumes them.


### Current safety delivery — PR100 delivered

This supersedes older stopped-unit entries below; rejected verdicts remain history.
Explicit human release of review-6d0883beff89678a committed; newly authorized
wrapper unit1a05595 preserves sudo/env executable positions and leading redirects.
RED5wrapper cases -> GREEN; vet/race pass. Differential4safe actions vsmainbase
identical stdout/stderr/exit. Independent public tests and vet/race pass.
Native review-1af9e7f3f396fad6 APPROVED, acknowledged and consumed.
Published https://github.com/Merxxotas/Scripts-DevOps-Practice/pull/100 head
1a05595b6e6a8406bf900e428e351012ab40f699 branchfix/audit-eventops-safety.
438diff lines retained as cohesive safety unit with tests/docs, no compression.
Copilot explicitly insufficientquota; exception applies, not completed review.
Exact-head hosted CI passed19checks, none pending/failing. PR100 merged with
explicitly authorized adminbypass at07289f6cc2c3ff3522cbe5ee10f7e06b7c9dd2d9.
Postmerge EventOps CI run46537181634 completed SUCCESS for exact mergecommit
07289f6cc2c3ff3522cbe5ee10f7e06b7c9dd2d9 in2m24. Nonblocking setup-go cache
annotations report root go.mod absent; tests/vet/race passed, no cache fix added.
Safety delivery COMPLETE. Human decision required before any later delivery cut.
Advisories lexicalsymlink watchpaths and portclose/rebind nonblocking, not fixed.


### Current safety blocker — wrapper regression, no publication

Human explicitly authorized correction/publication of immediate slice only and
stop before later cuts. Released review34ba terminal with exact human consent;
new unit cd524f6 added quote/escape-aware mkfs scanning. Independent S3-S7
checks passed for assigned cases; vet/race passed. Fresh review-6d0883beff89678a
found other substring false positives (echo root text, sha256sum pipeline).
Accepted correction188diff lines; worker3921b81 used141 and localtests/vet/racepass.
Targeted validator: original criteria PASS, correction regression FAIL TV-001:
wrapper commands sudo rm -rf / and env dd if=/dev/zero of=/dev/sda previously
rejected are now accepted. No tests executed by native validator; immutable
patch inspection establishes regression. Authority escalated/native_stop_required,
revision sha256:a26be6151186911a19168180a669d40412bb669764a6ab05b131cd66b3764a7b.
One correction exhausted; no auto retry/newlineage/release. Preserve deliverybranch
fix/audit-eventops-safety HEAD3921b81, not pushed, no PR. Fullslice419diff lines;
needs cohesive review workload decision before publication if later authorized.
Do not mark S5 complete; guardrail requires deliberate contract/boundary scope.
PR99 remains only delivered cut; later cuts paused as requested.


### Latest safety unit — stopped, not published

Human authorized fixing and publishing only the immediate safety slice, then stopping
before later delivery slices. Prior terminal review-edbd5f8498cbd039 was explicitly
released with maintainer authorization; its rejection was preserved.
New unit 293e5c0 fixed adjacent root redirections; independent public-interface
tests, vet and race suite passed. Fresh review-34ba1c5ebe283c3c required fixing
mkfs text false positives. Accepted correction plan100diff lines; ad9dabb used33.
Local RED/GREEN, vet and race suite passed, but targeted validator REJECTED:
escaped semicolon in harmless echo remains falsely rejected; quoted mkfs executable
is newly accepted, weakening the previous guard. Authority ESCALATED revision
sha256:f859fb7af5423c8cfd22a3360900b62fd1ca03339f98ddfec4b19fdba533f2e7.
Native stop required; no further automatic edit, retry, release or fresh review.
Preserve fix/audit-eventops-safety HEADad9dabb for diagnosis; nothing pushed or PR
created for this slice. PR99 remains the only delivered slice. Later cuts paused
per human instruction. The blocklist needs a deliberate shell-boundary approach,
not further ad-hoc regex patches. Existing untracked task files remain intact.


### Delivery status — PR99

Human selected `stacked-to-main`; push/PR/merge authorized only when checks pass.
First slice: https://github.com/Merxxotas/Scripts-DevOps-Practice/pull/99
Branch `fix/audit-ci-runners`, head `a1a0de64ee76bc21e848ed808477c8541b2b0a78`.
Native review `review-656b1ce1258937a8` approved and consumed. Independent
configuration comparison passed: eleven workflows, twelve label substitutions only.
Copilot reported insufficient quota explicitly; documented quota exception applies,
not a completed review. Hosted CI completed successfully: 163 checks, none failing
or pending, for exact head a1a0de64ee76bc21e848ed808477c8541b2b0a78. GitHub still
reports REVIEW_REQUIRED / BLOCKED; an approving review remains required.
PR99 merged with explicit human-authorized admin bypass at
`6845f7b9f1f781974350a082075aa5af062b364e`; post-merge CI passed in 2m49s.
Human capped waits at ten minutes; previous thirty-minute wait was stopped.

Next slice `fix/audit-eventops-safety` is NOT published. HEAD `9656423` includes
T3–T7 and an attempted root-argument false-positive correction. Native lineage
`review-edbd5f8498cbd039` is ESCALATED / native_stop_required after its one targeted
validator rejected the correction: adjacent redirection `rm -rf />cleanup.log`
is no longer detected. No automatic second correction, reset, recovery, new
lineage or bypass is authorized by that stop. Preserve this branch for diagnosis.
An independent suite/vet pass does not override the rejected native verdict.
Only offered continuation is read-only maintenance preflight; no mutation
authority granted. Delivery of dependent remaining slices is incomplete.


### L1 — 2026-11-30 · User request (verbatim)
"Bueno, creo que podemos agregarlo al proyecto de manera que si sigo con esta sesión
o una nueva se pueda saber donde quedamos y desde donde podemos continuar.
Y aparte de eso empezar a trabajar, tengo alrededor de 1 hora disponible para trabajar en esto"

Authorized scope: implement all tasks in priority order within the 1-hour session;
commit work-unit by work-unit on `fix/audit-remediation`; no merge to main without user approval.

### L2 — Session 1 completed (2026-11-30)
All 7 critical/high tasks completed on `fix/audit-remediation` (5 commits, 277 changed lines):

- T1 done · a1a0de6 — `macos-26` replaced with `macos-15` in all 11 workflows
- T2 done · n/a — log files were never git-tracked; `.gitignore` already covered them
- T3 done · eac8af6 — `-race` added to `go test` in `ci-eventops.yml`
- T4 done · daf2405 — Security Model section added to README; stale `macos-26` text also fixed
- T5 done · 8eeaba4 — `validateActionSafety()` + 13 test cases (all green)
- T6 done · 8eeaba4 — `validateWatchPath()` + 15 test cases including traversal (all green)
- T7 done · bf92e86 — dynamic port via `net.Listen("tcp","127.0.0.1:0")`; integration test passes

Next session: resume from T8 (coverage gates). Branch is ready to PR when the user decides.

### L3 — Session 2 progress

- Resumed on `fix/audit-remediation`; confirmed all six session-1 commits,
  including tracking commit `641a775`. No push, PR, or merge authorized.
- T8 inline implementation: `51e5c0b`. Python coverage 85.13%, 64 tests pass;
  Ruff check/format pass. Go race suite and vet pass, aggregate coverage 71.8%.
  Initial Go aggregate coverage was 68.1%; public logger tests close the gap.
  All production packages remain included via `-coverpkg=./...`.
- Independent T8 gate probes: 69.9% rejects, 70% accepts, missing total rejects.
  Independent suite execution unavailable: verifier requires isolated scratch
  but cannot reuse the existing Python environment there. One preparation
  correction exhausted; suites are parent-verified only. T8 remains partial.
- Native T8 review `review-55288cbc2e16bbbb` remains open: provider overload
  during readability capture; zero artifacts submitted. Fresh STATUS offers
  collect, manual action required; no retry performed. Never infer approval.
- T9 inline implementation: `a559657`. Parent and independent structural YAML
  checks pass: Python 9 jobs, Go 3; original steps, permissions and triggers
  unchanged. Hosted CI not run. Native review pending behind open T8 lineage.
- Slice boundary: session-1 baseline ends at `641a775`; T8 and T9 are separate
  work-unit commits. Branch now exceeds 400 authored changed lines in total;
  preserve per-tier/slice publishing decisions for the human.
- T10 listener decision: user selected "Loopback por defecto (recomendado)":
  default 127.0.0.1:9090, configurable bind for private Compose scraping.
  Existing webhook listener defaults remain unchanged.
- Three pre-existing untracked task files were preserved. Generated uv.lock
  and local Go coverage artifacts created this session were removed.
- Risk: item 5 (CI coverage enforcement, development dependency and matrices).
- Additions: logger tests are required to meet 70% without excluding code;
  pytest-cov and minimal pyproject configure the requested Python gate.

### L4 — Session 2 implementation and remaining proof

- T10 `73f85b0`: official Prometheus client, bounded counter/histogram labels,
  webhook middleware and executor outcomes. Separate metrics listener defaults
  to loopback with `--metrics-address` override. Focused tests observed RED
  (missing package/function), then GREEN; vet and race suite pass, coverage70.3%.
  Independent archive suite and vet passed after one cache setup correction;
  verifier still withheld an independent behavioral verdict. No more rechecks
  were launched. Metrics/native proof remains partial.
- T11 `68c4d8d`: development Dockerfile and three-service Compose. Config check
  passed. Initial Docker check failed because daemon was absent. User explicitly
  started Docker and authorized continuing. Real build/up succeeded; Prometheus
  target eventops:9090/metrics UP; Grafana database healthy and data source
  provisioned; unsigned webhook returned401. Compose down succeeded. Existing
  sysmon-watch/sysmon-prod stayed healthy. No stack containers remain.
  Independent verifier launch was rejected by admission; not retried. Native
  review and independent proof remain unavailable, so T11 is not marked done.
- T12 `5d90e51`: main-only wiki copy workflow, serial runs, explicit
  WIKI_SYNC_TOKEN prerequisite, credential-free remote URL, no automatic page
  deletion. Bash syntax/YAML and exact missing-token exit1 diagnostic passed
  parent and independent checks. Remote write not attempted or authorized.
  Verifier objected to including workflow-file path in trigger: declined
  because self-trigger is intentional and repository CI conventions include
  workflow paths; S13 does not forbid this. No code correction made.
- T13 `7fe068d`: all11 top-level module README files have one Production
  readiness section with specific deployment checks. Structural verification
  passed; passive docs require no runnable RED.
- Slice boundaries: T10, T11 and T12 are separate commits, as are T8/T9.
  No branch push, PR, Wiki write or merge performed.
- Pending: resolve native lineage review-55288cbc2e16bbbb without reset/recovery
  or inferred approval; then assess/review individual T9-T12 units, never the
  accumulated feature branch. Native run failed from provider overload; no
  automatic replay performed. Further provider attempts need fresh native
  continuation and applicable host confirmation.
- Pending proof: independent T8 suites (unavailable), independent T10 behavior
  verdict, independent T11 check, and authorized remote T12 first run/token setup.
- Native assess of committed T12/T13 range reports high/reviewDue true; this
  is not approval. Full individual-candidate review remains pending.
- Risk: item3 (shared executor/webhook instrumentation), item5 (CI, dependencies,
  containers), item2 (wiki publishing credential boundary).
- Additions: Dockerfile is needed to build the requested Compose service; inline
  Prometheus/Grafana configuration wires scraping and the data source without
  extra config files. Token setup documentation is required to operate Wiki sync.

### L5 — Context backstop and delivery authorization

This entry supersedes the pending review and proof statements in L3–L4 where
noted; those entries remain the historical record. Current HEAD: `cac9818` on
`fix/audit-remediation`.

- T8 native review `review-55288cbc2e16bbbb` CLOSED and consumed at `51e5c0b`.
  T9 native review `review-70bf88c0226ab0a7` CLOSED and consumed at `a559657`.
- T10 native review `review-95da1f50ec1ffcc6` CLOSED and consumed after
  correction `49653bc` (cherry-picked as `b84e9f7`). Its only required finding,
  metrics bind fatal handling, was fixed; 74 diff lines stayed within the
  140-line plan. Independent integrated verification at `b84e9f7` met S8,
  S10 and S11: Python 64 passed, 85.13% coverage; Go 37 top-level tests,
  all seven packages passed with race detection, 70.8% coverage, and vet passed.
  An earlier incomplete archive omitted the lab helper and caused eight
  failures; the full-module integrated archive resolved that setup issue.
- T11 native review `review-fe2d36c045279688` CLOSED and consumed at `68c4d8d`.
  Parent live Docker build, scrape, Grafana, 401 and down checks passed;
  independent proof remains unavailable, so T11 remains partial.
- T12 native review `review-853fd465d2b70f65` CLOSED and consumed after
  correction `e223ee0`, cherry-picked as `cac9818`: the main-ref checkout
  stale-event race was fixed in four diff lines within the eight-line plan.
  Remote write proof remains pending human token setup. The secret metadata
  query was blocked on safety grounds and was not retried.
- T13 remains done at `7fe068d`. T10 timeout metric classification and global
  registry count 2, and T12 empty-glob and deletion drift, are informational
  advisories, not automatic fixes.
- The human selected a stacked-to-main sequence and authorized publishing:

'Listo, procedamos entonces. Dale

Te doy permisos para hacer los push y PRs necesarios, incluso hacer el merge a los PRs si todo esta correcto, solo dale'

  Delivery still requires CI, Copilot review or an explicit quota exception,
  and one approval. The November waiver is historical and is not silently
  renewed. No PRs are open; the target default branch is `main` and the viewer
  has ADMIN access. No source rewrites are planned.

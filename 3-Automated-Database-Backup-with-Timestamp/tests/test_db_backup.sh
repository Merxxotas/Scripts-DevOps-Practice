#!/bin/bash
# ==============================================================================
# Test Suite: test_db_backup.sh
# Description: Automated integration and unit test suite for db_backup.sh.
#              Every test drives the public interface: flags, exit codes and
#              emitted output. The database dump tool is stubbed on PATH so the
#              suite never needs a real database.
# ==============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BACKUP_SCRIPT="$SCRIPT_DIR/db_backup.sh"
TEST_SANDBOX="$(mktemp -d "/tmp/test_db_backup.XXXXXX")"
STUB_DIR="$TEST_SANDBOX/stubs"
CAPTURE_FILE="$TEST_SANDBOX/dump_capture.txt"
ORIGINAL_PATH="$PATH"

readonly RED='\033[0;31m'
readonly GREEN='\033[0;32m'
readonly CYAN='\033[0;36m'
readonly RESET='\033[0m'

PASSED_TESTS=0
FAILED_TESTS=0

LAST_STDOUT=""
LAST_STDERR=""
LAST_EXIT_CODE=0

setup() {
    rm -rf "$TEST_SANDBOX"
    mkdir -p "$STUB_DIR"
    unset STUB_DUMP_FAIL STUB_DUMP_CAPTURE STUB_DB_NAME 2>/dev/null || true

    cat > "$STUB_DIR/mysqldump" <<'STUB'
#!/bin/bash
# Fake mysqldump. Writes a known payload to the output file named by -r or stdout,
# records its invocation, and honours STUB_DUMP_FAIL / STUB_DUMP_USAGE.
printf 'DUMP-CALLED\n' >> "${STUB_DUMP_CAPTURE:-/dev/null}"
if [[ "${STUB_DUMP_FAIL:-0}" == "1" ]]; then
    echo "mysqldump: simulated failure" >&2
    exit 1
fi
# Find output target: -r <file> or redirect; here we accept trailing positional db name
# and write to stdout unless -r given.
out=""
args=("$@")
i=0
while [[ $i -lt ${#args[@]} ]]; do
    if [[ "${args[$i]}" == "-r" ]]; then
        out="${args[$((i+1))]}"
        break
    fi
    i=$((i+1))
done
if [[ -n "$out" ]]; then
    printf 'FAKE SQL DUMP for %s\n' "${STUB_DB_NAME:-mydatabase}" > "$out"
else
    printf 'FAKE SQL DUMP for %s\n' "${STUB_DB_NAME:-mydatabase}"
fi
exit 0
STUB
    chmod +x "$STUB_DIR/mysqldump"

    cat > "$STUB_DIR/pg_dump" <<'STUB'
#!/bin/bash
printf 'DUMP-CALLED\n' >> "${STUB_DUMP_CAPTURE:-/dev/null}"
if [[ "${STUB_DUMP_FAIL:-0}" == "1" ]]; then
    echo "pg_dump: simulated failure" >&2
    exit 1
fi
out=""
args=("$@")
i=0
while [[ $i -lt ${#args[@]} ]]; do
    if [[ "${args[$i]}" == "-f" ]]; then
        out="${args[$((i+1))]}"
        break
    fi
    i=$((i+1))
done
if [[ -n "$out" ]]; then
    printf 'FAKE SQL DUMP for %s\n' "${STUB_DB_NAME:-mydatabase}" > "$out"
else
    printf 'FAKE SQL DUMP for %s\n' "${STUB_DB_NAME:-mydatabase}"
fi
exit 0
STUB
    chmod +x "$STUB_DIR/pg_dump"

    export PATH="$STUB_DIR:$ORIGINAL_PATH"
    export STUB_DUMP_CAPTURE="$CAPTURE_FILE"
}

teardown() {
    export PATH="$ORIGINAL_PATH"
    rm -rf "$TEST_SANDBOX"
    mkdir -p "$TEST_SANDBOX"
    : > "$CAPTURE_FILE" 2>/dev/null || true
}

run_backup() {
    local stdout_file="$TEST_SANDBOX/stdout.txt"
    local stderr_file="$TEST_SANDBOX/stderr.txt"
    local exit_code=0

    "$BACKUP_SCRIPT" "$@" >"$stdout_file" 2>"$stderr_file" || exit_code=$?

    LAST_STDOUT="$(cat "$stdout_file" 2>/dev/null || true)"
    LAST_STDERR="$(cat "$stderr_file" 2>/dev/null || true)"
    LAST_EXIT_CODE="$exit_code"
}

assert_equals() {
    local expected="$1" actual="$2" label="$3"
    if [[ "$expected" == "$actual" ]]; then
        printf "%b[PASS]%b %s\n" "$GREEN" "$RESET" "$label"
        ((PASSED_TESTS++)) || true
    else
        printf "%b[FAIL]%b %s (expected '%s', got '%s')\n" "$RED" "$RESET" "$label" "$expected" "$actual" >&2
        ((FAILED_TESTS++)) || true
    fi
}

assert_contains() {
    local haystack="$1" needle="$2" label="$3"
    if [[ "$haystack" == *"$needle"* ]]; then
        printf "%b[PASS]%b %s\n" "$GREEN" "$RESET" "$label"
        ((PASSED_TESTS++)) || true
    else
        printf "%b[FAIL]%b %s (missing '%s')\n" "$RED" "$RESET" "$label" "$needle" >&2
        ((FAILED_TESTS++)) || true
    fi
}

# ---------- tests ----------

test_help_menu() {
    setup
    run_backup --help
    assert_equals "0" "$LAST_EXIT_CODE" "Test 1a: --help exits 0"
    assert_contains "$LAST_STDOUT" "Database Backup Utility" "Test 1b: help names the tool"
    teardown
}

test_unknown_flag() {
    setup
    run_backup --frobnicate
    assert_equals "1" "$LAST_EXIT_CODE" "Test 2: unknown flag exits 1"
    teardown
}

test_missing_password() {
    setup
    unset DB_BACKUP_PASSWORD 2>/dev/null || true
    run_backup --db-name foo --backup-dir "$TEST_SANDBOX/bk" --notify none 2>/dev/null || true
    # password required
    run_backup --db-name foo --backup-dir "$TEST_SANDBOX/bk"
    assert_equals "1" "$LAST_EXIT_CODE" "Test 3: missing password exits 1"
    teardown
}

test_db_type_validation() {
    setup
    run_backup --db-type oracle --db-password secret --backup-dir "$TEST_SANDBOX/bk"
    assert_equals "1" "$LAST_EXIT_CODE" "Test 4a: unsupported db type exits 1"
    teardown
}

test_retention_validation() {
    setup
    run_backup --db-password secret --retention-days 5000 --backup-dir "$TEST_SANDBOX/bk"
    assert_equals "1" "$LAST_EXIT_CODE" "Test 5a: retention out of range exits 1"
    run_backup --db-password secret --retention-days abc --backup-dir "$TEST_SANDBOX/bk"
    assert_equals "1" "$LAST_EXIT_CODE" "Test 5b: non-numeric retention exits 1"
    teardown
}

test_guardrail_blocked_path() {
    setup
    run_backup --db-password secret --backup-dir /etc
    assert_equals "1" "$LAST_EXIT_CODE" "Test 6a: blocked path /etc exits 1"
    run_backup --db-password secret --backup-dir /
    assert_equals "1" "$LAST_EXIT_CODE" "Test 6b: blocked path / exits 1"
    teardown
}

test_dry_run() {
    setup
    export STUB_DUMP_CAPTURE="$CAPTURE_FILE"
    : > "$CAPTURE_FILE"
    run_backup --db-password secret --backup-dir "$TEST_SANDBOX/bk" --dry-run
    assert_equals "0" "$LAST_EXIT_CODE" "Test 7a: dry-run exits 0"
    assert_contains "$LAST_STDOUT" "DRY RUN" "Test 7b: dry-run announces itself"
    # dump tool must NOT have been invoked
    if [[ -s "$CAPTURE_FILE" ]]; then
        printf "%b[FAIL]%b Test 7c: dump tool was invoked during dry-run\n" "$RED" "$RESET" >&2
        ((FAILED_TESTS++)) || true
    else
        printf "%b[PASS]%b Test 7c: dump tool not invoked during dry-run\n" "$GREEN" "$RESET"
        ((PASSED_TESTS++)) || true
    fi
    teardown
}

test_backup_created() {
    setup
    export STUB_DUMP_CAPTURE="$CAPTURE_FILE"
    : > "$CAPTURE_FILE"
    local bk="$TEST_SANDBOX/bk"
    run_backup --db-password secret --backup-dir "$bk"
    assert_equals "0" "$LAST_EXIT_CODE" "Test 8a: backup exits 0"
    # a compressed file should exist
    local found
    found="$(find "$bk" -name '*.sql.gz' 2>/dev/null | head -1)"
    if [[ -n "$found" ]]; then
        printf "%b[PASS]%b Test 8b: compressed backup created\n" "$GREEN" "$RESET"
        ((PASSED_TESTS++)) || true
    else
        printf "%b[FAIL]%b Test 8b: no compressed backup found\n" "$RED" "$RESET" >&2
        ((FAILED_TESTS++)) || true
    fi
    teardown
}

test_dump_failure() {
    setup
    export STUB_DUMP_FAIL=1
    export STUB_DUMP_CAPTURE="$CAPTURE_FILE"
    : > "$CAPTURE_FILE"
    local bk="$TEST_SANDBOX/bk"
    run_backup --db-password secret --backup-dir "$bk"
    assert_equals "2" "$LAST_EXIT_CODE" "Test 9: dump failure exits 2"
    teardown
}

test_retention_prunes_old() {
    setup
    export STUB_DUMP_CAPTURE="$CAPTURE_FILE"
    : > "$CAPTURE_FILE"
    local bk="$TEST_SANDBOX/bk"
    mkdir -p "$bk"
    # create an old backup file (portable mtime: 10 days ago)
    : > "$bk/mysql_mydatabase_20200101_000000.sql.gz"
    python3 - "$bk/mysql_mydatabase_20200101_000000.sql.gz" <<'PYEOF'
import os, sys, time
p = sys.argv[1]
t = time.time() - 10 * 86400
os.utime(p, (t, t))
PYEOF
    run_backup --db-password secret --backup-dir "$bk" --retention-days 7
    assert_equals "0" "$LAST_EXIT_CODE" "Test 10a: backup exits 0"
    if [[ ! -f "$bk/mysql_mydatabase_20200101_000000.sql.gz" ]]; then
        printf "%b[PASS]%b Test 10b: old backup pruned\n" "$GREEN" "$RESET"
        ((PASSED_TESTS++)) || true
    else
        printf "%b[FAIL]%b Test 10b: old backup not pruned\n" "$RED" "$RESET" >&2
        ((FAILED_TESTS++)) || true
    fi
    teardown
}

test_postgresql_backend() {
    setup
    export STUB_DUMP_CAPTURE="$CAPTURE_FILE"
    : > "$CAPTURE_FILE"
    local bk="$TEST_SANDBOX/bk"
    run_backup --db-type postgresql --db-password secret --backup-dir "$bk"
    assert_equals "0" "$LAST_EXIT_CODE" "Test 11a: postgresql backup exits 0"
    local found
    found="$(find "$bk" -name 'postgresql_*.sql.gz' 2>/dev/null | head -1)"
    if [[ -n "$found" ]]; then
        printf "%b[PASS]%b Test 11b: postgresql backup created\n" "$GREEN" "$RESET"
        ((PASSED_TESTS++)) || true
    else
        printf "%b[FAIL]%b Test 11b: no postgresql backup found\n" "$RED" "$RESET" >&2
        ((FAILED_TESTS++)) || true
    fi
    teardown
}

test_password_from_env() {
    setup
    export DB_BACKUP_PASSWORD=secret
    export STUB_DUMP_CAPTURE="$CAPTURE_FILE"
    : > "$CAPTURE_FILE"
    local bk="$TEST_SANDBOX/bk"
    run_backup --db-name foo --backup-dir "$bk"
    assert_equals "0" "$LAST_EXIT_CODE" "Test 12: password from env exits 0"
    unset DB_BACKUP_PASSWORD
    teardown
}

test_no_compress() {
    setup
    export STUB_DUMP_CAPTURE="$CAPTURE_FILE"
    : > "$CAPTURE_FILE"
    local bk="$TEST_SANDBOX/bk"
    run_backup --db-password secret --backup-dir "$bk" --no-compress
    assert_equals "0" "$LAST_EXIT_CODE" "Test 13a: no-compress exits 0"
    local found
    found="$(find "$bk" -name '*.sql' 2>/dev/null | head -1)"
    if [[ -n "$found" ]]; then
        printf "%b[PASS]%b Test 13b: raw .sql retained when --no-compress\n" "$GREEN" "$RESET"
        ((PASSED_TESTS++)) || true
    else
        printf "%b[FAIL]%b Test 13b: no raw .sql found\n" "$RED" "$RESET" >&2
        ((FAILED_TESTS++)) || true
    fi
    teardown
}

test_audit_log() {
    setup
    export STUB_DUMP_CAPTURE="$CAPTURE_FILE"
    : > "$CAPTURE_FILE"
    local bk="$TEST_SANDBOX/bk"
    local audit="$TEST_SANDBOX/audit.log"
    run_backup --db-password secret --backup-dir "$bk" -l "$audit"
    assert_equals "0" "$LAST_EXIT_CODE" "Test 14a: backup with audit exits 0"
    if [[ -f "$audit" ]]; then
        printf "%b[PASS]%b Test 14b: audit log created\n" "$GREEN" "$RESET"
        ((PASSED_TESTS++)) || true
    else
        printf "%b[FAIL]%b Test 14b: audit log not created\n" "$RED" "$RESET" >&2
        ((FAILED_TESTS++)) || true
    fi
    teardown
}

# Parity: ensure help mentions both backends
test_help_mentions_backends() {
    setup
    run_backup --help
    assert_contains "$LAST_STDOUT" "mysql" "Test 15a: help mentions mysql"
    assert_contains "$LAST_STDOUT" "postgresql" "Test 15b: help mentions postgresql"
    teardown
}

test_lab1_walkthrough() {
    set -euo pipefail
    fail_probe() { printf 'Lab 1 probe: %s\n' "$*" >&2; exit 1; }
    local lab_doc="$SCRIPT_DIR/docs/labs/LAB1_BACKUP_AND_DRY_RUN.md"
    local probe
    probe=$(mktemp -d /tmp/test-db-lab1.XXXXXX)
    # Bind the path now: the EXIT trap may run after the function's locals expire.
    # shellcheck disable=SC2064
    trap "rm -rf -- $(printf '%q' "$probe")" EXIT
    mkdir -p "$probe/temp root" "$probe/outside" "$probe/caller-bin"
    printf 'existing backup\n' > "$probe/outside/keep.sql"
    printf 'existing temp file\n' > "$probe/temp root/note"
    printf '%s\n' '#!/bin/sh' ": > \"\$FALLBACK_MARK\"" 'exit 99' \
        > "$probe/caller-bin/mysqldump"
    cp "$probe/caller-bin/mysqldump" "$probe/caller-bin/pg_dump"
    chmod +x "$probe/caller-bin/mysqldump" "$probe/caller-bin/pg_dump"

    # The old walkthrough is unsafe to execute, so require the child-shell wrapper first.
    awk '/^```bash$/ { block = 1; next } /^```$/ && block { exit } block' \
        "$lab_doc" > "$probe/walkthrough.sh"
    grep -Fxq "BASH_ENV=/dev/null bash <<'LAB'" "$probe/walkthrough.sh" ||
        fail_probe 'The walkthrough must run in a child Bash shell.'

    local -x PATH="$probe/caller-bin:$ORIGINAL_PATH" TMPDIR="$probe/temp root"
    local -x DB_BACKUP_PASSWORD=caller-placeholder FALLBACK_MARK="$probe/fallback-called"
    local caller_path="$PATH" caller_mask
    caller_mask=$(umask)
    shopt -s failglob
    export BASHOPTS
    cd "$SCRIPT_DIR"
    # shellcheck source=/dev/null
    if ! source "$probe/walkthrough.sh" > "$probe/stdout" 2> "$probe/stderr"; then
        cat "$probe/stdout" "$probe/stderr" >&2
        fail_probe 'The walkthrough did not exit 0.'
    fi
    diff -u - "$probe/stdout" <<'EXPECTED'
MySQL: exit=0 (compressed fake dump)
Dry run: exit=0 (no dump; backup fixtures unchanged)
PostgreSQL: exit=0 (uncompressed fake dump)
Lab 1 checks passed.
EXPECTED
    [[ ! -s "$probe/stderr" ]] || { cat "$probe/stderr" >&2; exit 1; }
    [[ "$PATH" == "$caller_path" && "$DB_BACKUP_PASSWORD" == caller-placeholder ]] ||
        fail_probe 'The walkthrough changed the caller PATH or password.'
    [[ "$PWD" == "$SCRIPT_DIR" && "$(umask)" == "$caller_mask" ]] ||
        fail_probe 'The walkthrough changed the caller directory or umask.'
    [[ "$TMPDIR" == "$probe/temp root" ]] || fail_probe 'The walkthrough changed TMPDIR.'
    shopt -q failglob || fail_probe 'The walkthrough disabled caller failglob.'
    [[ ! -e "$FALLBACK_MARK" ]] || fail_probe 'The walkthrough ran a fallback client.'
    [[ $(find "$TMPDIR" -mindepth 1 -maxdepth 1 -print) == "$TMPDIR/note" ]] ||
        fail_probe 'Cleanup did not leave exactly the pre-existing temp file.'
    diff -u <(printf 'existing backup\n') "$probe/outside/keep.sql"
    diff -u <(printf 'existing temp file\n') "$TMPDIR/note"

    # An ineffective chmod must not let either lookup fall through to the caller's PATH.
    printf '%s\n' '#!/bin/sh' 'exit 0' > "$probe/caller-bin/chmod"
    chmod +x "$probe/caller-bin/chmod"
    local status=0
    # Bash 3.2 can exit the probe on a failing source even inside an OR-list.
    # shellcheck source=/dev/null
    (source "$probe/walkthrough.sh") > "$probe/stdout" 2> "$probe/stderr" || status=$?
    [[ ! -e "$FALLBACK_MARK" ]] || fail_probe 'The failed setup ran a fallback client.'
    if [[ "$status" != 1 || -s "$probe/stdout" ]]; then
        cat "$probe/stdout" "$probe/stderr" >&2
        fail_probe "Expected failed setup to exit 1 with empty stdout; got exit $status."
    fi
    diff -u <(printf 'Lab 1: Fake mysqldump did not resolve.\n') "$probe/stderr"
    [[ $(find "$TMPDIR" -mindepth 1 -maxdepth 1 -print) == "$TMPDIR/note" ]] ||
        fail_probe 'Cleanup after failed setup did not leave exactly the pre-existing temp file.'
}

test_lab2_walkthrough() (
    set -euo pipefail
    local lab_doc="$SCRIPT_DIR/docs/labs/LAB2_EXIT_CODES_AND_RETENTION.md"
    local probe
    probe=$(mktemp -d /tmp/test-db-lab2.XXXXXX)
    trap 'rm -rf -- "$probe"' EXIT
    mkdir -p "$probe/temp root" "$probe/outside/backups" "$probe/caller-bin"
    printf 'existing backup\n' > "$probe/outside/backups/keep.sql"
    printf 'existing lab files\n' > "$probe/temp root/note"
    printf '#!/bin/sh\nprintf "Unexpected caller mysqldump\\n" >&2\nexit 99\n' \
        > "$probe/caller-bin/mysqldump"
    chmod +x "$probe/caller-bin/mysqldump"

    # Do not run the old unsafe setup: require the child-shell walkthrough first.
    awk '/^```bash$/ { block = 1; next } /^```$/ && block { exit } block' \
        "$lab_doc" > "$probe/walkthrough.sh"
    if ! grep -Fxq "BASH_ENV=/dev/null bash <<'LAB'" "$probe/walkthrough.sh"; then
        printf 'Lab 2 must run in a child Bash shell.\n' >&2
        exit 1
    fi

    export PATH="$probe/caller-bin:$ORIGINAL_PATH"
    export TMPDIR="$probe/temp root"
    export DB_BACKUP_PASSWORD=caller-placeholder MYSQL_PWD=caller-mysql
    local caller_path="$PATH" caller_mask
    caller_mask=$(umask)
    cd "$SCRIPT_DIR"
    # shellcheck source=/dev/null
    if ! source "$probe/walkthrough.sh" > "$probe/stdout" 2> "$probe/stderr"; then
        cat "$probe/stdout" "$probe/stderr" >&2
        exit 1
    fi

    diff -u - "$probe/stdout" <<'EXPECTED'
Success: exit=0 (compressed fake dump)
Missing password: exit=1
System path: exit=1
Bad retention: exit=1
Failed dump: exit=2 (partial file removed; failure audited)
Retention: exit=0 (pruned 3; kept recent and unrelated files)
Lab 2 checks passed.
EXPECTED
    [[ ! -s "$probe/stderr" ]] || { cat "$probe/stderr" >&2; exit 1; }
    [[ "$PATH" == "$caller_path" && "$DB_BACKUP_PASSWORD" == caller-placeholder ]]
    [[ "$MYSQL_PWD" == caller-mysql && "$TMPDIR" == "$probe/temp root" ]]
    [[ "$PWD" == "$SCRIPT_DIR" && "$(umask)" == "$caller_mask" ]]
    diff -u <(printf 'existing backup\n') "$probe/outside/backups/keep.sql"
    diff -u <(printf 'existing lab files\n') "$probe/temp root/note"
    [[ $(find "$TMPDIR" -mindepth 1 -maxdepth 1 -print) == "$TMPDIR/note" ]]
)

# Run all tests
printf "%bStarting DB Backup Test Suite...%b\n" "$CYAN" "$RESET"
test_json_dry_run() {
    setup
    export STUB_DUMP_CAPTURE="$CAPTURE_FILE"
    : > "$CAPTURE_FILE"
    run_backup --db-password secret --backup-dir "$TEST_SANDBOX/bk" --dry-run --json
    assert_equals "0" "$LAST_EXIT_CODE" "Test JSONa: --json dry-run exits 0"
    assert_contains "$LAST_STDOUT" '"outcome": "dry-run"' "Test JSONb: json outcome dry-run"
    assert_contains "$LAST_STDOUT" '"db_type"' "Test JSONc: json db_type field"
}

test_csv_dry_run() {
    setup
    export STUB_DUMP_CAPTURE="$CAPTURE_FILE"
    : > "$CAPTURE_FILE"
    run_backup --db-password secret --backup-dir "$TEST_SANDBOX/bk" --dry-run --csv
    assert_equals "0" "$LAST_EXIT_CODE" "Test CSVa: --csv dry-run exits 0"
    assert_contains "$LAST_STDOUT" "db_type,db_name,backup_file" "Test CSVb: csv header"
}

test_json_csv_mutual() {
    setup
    export STUB_DUMP_CAPTURE="$CAPTURE_FILE"
    : > "$CAPTURE_FILE"
    run_backup --db-password secret --backup-dir "$TEST_SANDBOX/bk" --dry-run --json --csv
    assert_equals "1" "$LAST_EXIT_CODE" "Test MUTa: mutual exclusion exits 1"
}

test_missing_trailing_option_values() {
    local flag
    for flag in -t --db-type -n --db-name -u --db-user --db-password -d --backup-dir \
        -r --retention-days -l --log-file; do
        setup
        run_backup "$flag"
        assert_equals "1" "$LAST_EXIT_CODE" "Test 16 ($flag): trailing missing value exits 1"
        assert_contains "$LAST_STDERR" "requires a value" \
            "Test 16 ($flag): stderr reports missing value"
        assert_equals "" "$LAST_STDOUT" "Test 16 ($flag): stdout is empty"
        teardown
    done
}

test_empty_option_values() {
    local flag
    for flag in -t -n -u --db-password -d -r -l; do
        setup
        run_backup --db-password secret --backup-dir "$TEST_SANDBOX/bk" "$flag" "" --dry-run
        assert_equals "1" "$LAST_EXIT_CODE" "Test 17 ($flag): empty value exits 1"
        assert_contains "$LAST_STDERR" "requires a value" \
            "Test 17 ($flag): stderr reports empty value"
        assert_equals "" "$LAST_STDOUT" "Test 17 ($flag): stdout is empty"
        teardown
    done
}

test_valid_zero_retention_regression() {
    setup
    run_backup --db-password secret --backup-dir "$TEST_SANDBOX/bk" --retention-days 0 --dry-run
    assert_equals "0" "$LAST_EXIT_CODE" "Test 18: zero retention-days dry-run exits 0"
    teardown
}

test_help_menu
test_unknown_flag
test_missing_password
test_db_type_validation
test_retention_validation
test_guardrail_blocked_path
test_dry_run
test_backup_created
test_dump_failure
test_retention_prunes_old
test_postgresql_backend
test_password_from_env
test_no_compress
test_audit_log
test_help_mentions_backends
test_json_dry_run
test_csv_dry_run
test_json_csv_mutual
test_json_csv_escaping() {
    setup
    local dbname='app"db\x y' bk="$TEST_SANDBOX/bk \"q\" \\ dir"
    run_backup --db-name "$dbname" --db-password secret --backup-dir "$bk" --dry-run --json
    assert_equals "0" "$LAST_EXIT_CODE" "Test 19a: tricky --json exits 0"
    assert_equals "$dbname" "$(printf '%s' "$LAST_STDOUT" | python3 -c \
        'import json,sys; print(json.load(sys.stdin)["db_name"])' 2>/dev/null || echo INVALID)" \
        "Test 19b: JSON escaped db_name"
    run_backup --db-name "$dbname" --db-password secret --backup-dir "$bk" --dry-run --csv
    assert_equals "0" "$LAST_EXIT_CODE" "Test 19c: tricky --csv exits 0"
    assert_equals "$dbname" "$(printf '%s' "$LAST_STDOUT" | python3 -c \
        'import csv,sys; print(list(csv.reader(sys.stdin))[1][1])' 2>/dev/null || echo INVALID)" \
        "Test 19d: CSV escaped db_name"
    teardown
}

test_json_csv_outcomes_escaping() {
    setup
    export STUB_DUMP_CAPTURE="$CAPTURE_FILE"
    : > "$CAPTURE_FILE"
    local dbname=$'app"db,x\ty\nz' bk="$TEST_SANDBOX/bk \"q\", \\ dir"
    mkdir -p "$bk"
    : > "$bk/old_backup.sql"
    python3 - "$bk/old_backup.sql" <<'PYEOF'
import os, sys, time
t = time.time() - 10 * 86400
os.utime(sys.argv[1], (t, t))
PYEOF
    run_backup --db-name "$dbname" --db-password secret --backup-dir "$bk" --json
    assert_equals "0" "$LAST_EXIT_CODE" "Test 20a: tricky success --json exits 0"
    assert_equals "$dbname|1|success" "$(printf '%s' "$LAST_STDOUT" | python3 -c \
        'import json,sys; d=json.load(sys.stdin); print(d["db_name"]+"|"+str(d["pruned"])+"|"+d["outcome"])' \
        2>/dev/null || echo INVALID)" "Test 20b: tricky success --json round-trips"
    run_backup --db-name "$dbname" --db-password secret --backup-dir "$bk" --no-compress --csv
    assert_equals "0" "$LAST_EXIT_CODE" "Test 20c: tricky --no-compress --csv exits 0"
    assert_equals "$dbname|false|0|success" "$(printf '%s' "$LAST_STDOUT" | python3 -c \
        'import csv,io,sys; r=list(csv.reader(io.StringIO(sys.stdin.read(),newline="")))[1]; print(r[1]+"|"+r[3]+"|"+r[5]+"|"+r[6])' \
        2>/dev/null || echo INVALID)" "Test 20d: tricky --no-compress --csv round-trips"
    STUB_DUMP_FAIL=1 run_backup --db-name "$dbname" --db-password secret --backup-dir "$bk" --json
    assert_equals "2" "$LAST_EXIT_CODE" "Test 20e: tricky failed dump --json exits 2"
    assert_equals "$dbname|False|failed" "$(printf '%s' "$LAST_STDOUT" | python3 -c \
        'import json,sys; d=json.load(sys.stdin); print(d["db_name"]+"|"+str("pruned" in d)+"|"+d["outcome"])' \
        2>/dev/null || echo INVALID)" "Test 20f: failed dump --json omits pruned"
    local bad_gzip="$TEST_SANDBOX/bad_gzip"
    mkdir -p "$bad_gzip"
    printf '#!/bin/sh\nexit 1\n' > "$bad_gzip/gzip"
    chmod +x "$bad_gzip/gzip"
    PATH="$bad_gzip:$STUB_DIR:$ORIGINAL_PATH" run_backup --db-name "$dbname" \
        --db-password secret --backup-dir "$bk" --csv
    assert_equals "2" "$LAST_EXIT_CODE" "Test 20g: tricky failed gzip --csv exits 2"
    assert_equals "$dbname|false|failed" "$(printf '%s' "$LAST_STDOUT" | python3 -c \
        'import csv,io,sys; r=list(csv.reader(io.StringIO(sys.stdin.read(),newline="")))[1]; print(f"{r[1]}|{r[3]}|{r[5]}")' \
        2>/dev/null || echo INVALID)" "Test 20h: failed gzip --csv omits pruned"
    teardown
}

test_missing_trailing_option_values
test_empty_option_values
test_valid_zero_retention_regression
test_json_csv_escaping
test_json_csv_outcomes_escaping
# Capture the subshell status without disabling errexit inside the probe.
set +e
test_lab2_walkthrough
lab2_status=$?
set -e
assert_equals "0" "$lab2_status" "Lab 2: documented walkthrough is safe and self-checking"

set +e
( test_lab1_walkthrough )
lab1_status=$?
set -e
assert_equals "0" "$lab1_status" "Lab 1: documented walkthrough is safe and self-checking"

printf "============================================================\n"
printf "Tests Summary: %b%d Passed%b, %b%d Failed%b\n" "$GREEN" "$PASSED_TESTS" "$RESET" "$RED" "$FAILED_TESTS" "$RESET"
printf "============================================================\n"

if [[ "$FAILED_TESTS" -gt 0 ]]; then
    exit 1
fi
exit 0
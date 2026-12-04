#!/bin/bash
# ==============================================================================
# Test Suite: test_kill_high_cpu.sh
# ==============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
KILLER_SCRIPT="$SCRIPT_DIR/kill_high_cpu.sh"
TEST_SANDBOX="$(mktemp -d "/tmp/test_kill_high_cpu.XXXXXX")"
FAKE_BIN="$TEST_SANDBOX/bin"
mkdir -p "$FAKE_BIN"

readonly RED='\033[0;31m'
readonly GREEN='\033[0;32m'
readonly RESET='\033[0m'

PASSED_TESTS=0
FAILED_TESTS=0

LAST_STDOUT=""
LAST_STDERR=""
LAST_EXIT_CODE=0

# Fake ps: prints lines from $TEST_SANDBOX/ps_output (format: "PID PPID PCPU COMM")
cat > "$FAKE_BIN/ps" <<'EOF'
#!/bin/bash
if [[ -f "$TEST_SANDBOX/ps_output" ]]; then
    cat "$TEST_SANDBOX/ps_output"
fi
exit 0
EOF
chmod +x "$FAKE_BIN/ps"

# Fake kill: succeeds unless $TEST_SANDBOX/kill_fail_<pid> exists
cat > "$FAKE_BIN/kill" <<'EOF'
#!/bin/bash
# args: [signal] pid  (e.g. -TERM 500, -0 500, -9 500)
pid="${!#}"
# kill -0 existence check
if [[ "$1" == "-0" ]]; then
    if grep -qx "$pid" "$TEST_SANDBOX/killed_pids" 2>/dev/null; then
        exit 1   # process gone
    fi
    # if a fail marker exists, process doesn't exist
    if [[ -f "$TEST_SANDBOX/kill_fail_${pid}" ]]; then
        exit 1
    fi
    exit 0
fi
# actual kill
if [[ -f "$TEST_SANDBOX/kill_fail_${pid}" ]]; then
    exit 1
fi
echo "$pid" >> "$TEST_SANDBOX/killed_pids" 2>/dev/null || true
exit 0
EOF
chmod +x "$FAKE_BIN/kill"

export TEST_SANDBOX
export PATH="$FAKE_BIN:$PATH"

setup() {
    rm -f "$TEST_SANDBOX"/ps_output "$TEST_SANDBOX"/killed_pids "$TEST_SANDBOX"/kill_fail_* "$TEST_SANDBOX"/stdout.txt "$TEST_SANDBOX"/stderr.txt
}

run_killer() {
    local stdout_file="$TEST_SANDBOX/stdout.txt"
    local stderr_file="$TEST_SANDBOX/stderr.txt"
    local exit_code=0
    "$KILLER_SCRIPT" "$@" >"$stdout_file" 2>"$stderr_file" || exit_code=$?
    LAST_STDOUT="$(cat "$stdout_file" 2>/dev/null || true)"
    LAST_STDERR="$(cat "$stderr_file" 2>/dev/null || true)"
    LAST_EXIT_CODE="$exit_code"
}

assert_equals() {
    local expected="$1" actual="$2" label="$3"
    if [[ "$expected" == "$actual" ]]; then
        printf "%b[PASS]%b %s\n" "$GREEN" "$RESET" "$label"; ((PASSED_TESTS++)) || true
    else
        printf "%b[FAIL]%b %s (expected '%s', got '%s')\n" "$RED" "$RESET" "$label" "$expected" "$actual" >&2; ((FAILED_TESTS++)) || true
    fi
}

assert_contains() {
    local haystack="$1" needle="$2" label="$3"
    if [[ "$haystack" == *"$needle"* ]]; then
        printf "%b[PASS]%b %s\n" "$GREEN" "$RESET" "$label"; ((PASSED_TESTS++)) || true
    else
        printf "%b[FAIL]%b %s (missing '%s')\n" "$RED" "$RESET" "$label" "$needle" >&2; ((FAILED_TESTS++)) || true
    fi
}

assert_file_exists() {
    local path="$1" label="$2"
    if [[ -f "$path" ]]; then
        printf "%b[PASS]%b %s\n" "$GREEN" "$RESET" "$label"; ((PASSED_TESTS++)) || true
    else
        printf "%b[FAIL]%b %s (file missing: %s)\n" "$RED" "$RESET" "$label" "$path" >&2; ((FAILED_TESTS++)) || true
    fi
}

assert_valid_json() {
    local label="$1"
    if ! command -v python3 >/dev/null 2>&1; then
        printf "%b[SKIP]%b %s (python3 unavailable)\n" "$GREEN" "$RESET" "$label"
        return 0
    fi
    if printf '%s' "$LAST_STDOUT" | python3 -c 'import json,sys; json.load(sys.stdin)' >/dev/null 2>&1; then
        printf "%b[PASS]%b %s\n" "$GREEN" "$RESET" "$label"; ((PASSED_TESTS++)) || true
    else
        printf "%b[FAIL]%b %s (stdout is not valid JSON)\n" "$RED" "$RESET" "$label" >&2; ((FAILED_TESTS++)) || true
    fi
}

# ---------- tests ----------

# Test 1: help
setup
run_killer -h
assert_equals 0 "$LAST_EXIT_CODE" "Test 1a: -h exits 0"
assert_contains "$LAST_STDOUT" "Usage" "Test 1b: help shows usage"

# Test 2: invalid threshold (negative)
setup
echo "100 1 90.0 firefox" > "$TEST_SANDBOX/ps_output"
run_killer -t -5
assert_equals 1 "$LAST_EXIT_CODE" "Test 2: negative threshold exits 1"

# Test 3: non-numeric threshold
setup
echo "100 1 90.0 firefox" > "$TEST_SANDBOX/ps_output"
run_killer -t abc
assert_equals 1 "$LAST_EXIT_CODE" "Test 3: non-numeric threshold exits 1"

# Test 4: no candidates
setup
printf "1 0 1.0 init\n2 1 2.0 kthreadd\n" > "$TEST_SANDBOX/ps_output"
run_killer -t 50
assert_equals 0 "$LAST_EXIT_CODE" "Test 4a: no candidates exits 0"
assert_contains "$LAST_STDOUT" "No processes exceeding" "Test 4b: no-candidates message"

# Test 5: dry-run
setup
printf "100 1 90.0 firefox\n200 1 80.0 chrome\n" > "$TEST_SANDBOX/ps_output"
run_killer --dry-run
assert_equals 0 "$LAST_EXIT_CODE" "Test 5a: dry-run exits 0"
assert_contains "$LAST_STDOUT" "DRY RUN" "Test 5b: dry-run label"
# no kill recorded
if [[ -f "$TEST_SANDBOX/killed_pids" ]]; then
    printf "%b[FAIL]%b Test 5c: dry-run killed a process\n" "$RED" "$RESET" >&2; ((FAILED_TESTS++)) || true
else
    printf "%b[PASS]%b Test 5c: dry-run did not kill\n" "$GREEN" "$RESET"; ((PASSED_TESTS++)) || true
fi

# Test 6: guardrails exclude PID 1 and kernel threads
setup
printf "1 0 99.0 init\n2 1 90.0 [kthreadd]\n999 1 95.0 badproc\n" > "$TEST_SANDBOX/ps_output"
run_killer -t 50 --auto-kill
assert_equals 0 "$LAST_EXIT_CODE" "Test 6a: guardrails run exits 0"
# killed_pids should contain 999 only
if [[ -f "$TEST_SANDBOX/killed_pids" ]]; then
    kc=$(wc -l < "$TEST_SANDBOX/killed_pids" | tr -d ' ')
    assert_equals "1" "$kc" "Test 6b: only one process killed (guardrails)"
    if grep -qx "999" "$TEST_SANDBOX/killed_pids"; then
        printf "%b[PASS]%b Test 6c: correct pid killed\n" "$GREEN" "$RESET"; ((PASSED_TESTS++)) || true
    else
        printf "%b[FAIL]%b Test 6c: wrong pid killed\n" "$RED" "$RESET" >&2; ((FAILED_TESTS++)) || true
    fi
else
    printf "%b[FAIL]%b Test 6b: no kill recorded\n" "$RED" "$RESET" >&2; ((FAILED_TESTS++)) || true
fi

# Test 7: auto-kill success
setup
printf "500 1 88.0 runaway\n" > "$TEST_SANDBOX/ps_output"
run_killer -t 50 --auto-kill
assert_equals 0 "$LAST_EXIT_CODE" "Test 7a: auto-kill exits 0"
assert_contains "$LAST_STDOUT" "killed" "Test 7b: killed message"

# Test 8: kill failure -> exit 2
setup
printf "700 1 92.0 doomed\n" > "$TEST_SANDBOX/ps_output"
touch "$TEST_SANDBOX/kill_fail_700"
run_killer -t 50 --auto-kill
assert_equals 2 "$LAST_EXIT_CODE" "Test 8a: kill failure exits 2"
assert_contains "$LAST_STDERR" "Failed to kill" "Test 8b: failure message"

# Test 9: audit log
setup
printf "500 1 88.0 runaway\n" > "$TEST_SANDBOX/ps_output"
audit="$TEST_SANDBOX/audit.log"
run_killer -t 50 --auto-kill --audit-log "$audit"
assert_equals 0 "$LAST_EXIT_CODE" "Test 9a: audit run exits 0"
assert_file_exists "$audit" "Test 9b: audit file created"

# Test 10: verbose
setup
printf "500 1 88.0 runaway\n" > "$TEST_SANDBOX/ps_output"
run_killer -t 50 --auto-kill -v
assert_equals 0 "$LAST_EXIT_CODE" "Test 10: verbose exits 0"

# Test 11: self/parent excluded (uses $$ and PPID guard)
setup
printf "%s 1 99.0 selfproc\n" "$$" > "$TEST_SANDBOX/ps_output"
run_killer -t 50 --auto-kill
assert_equals 0 "$LAST_EXIT_CODE" "Test 11a: self-only exits 0"
if [[ -f "$TEST_SANDBOX/killed_pids" ]]; then
    printf "%b[FAIL]%b Test 11b: self was killed\n" "$RED" "$RESET" >&2; ((FAILED_TESTS++)) || true
else
    printf "%b[PASS]%b Test 11b: self not killed\n" "$GREEN" "$RESET"; ((PASSED_TESTS++)) || true
fi

# Test 12: unknown option
setup
printf "500 1 88.0 runaway\n" > "$TEST_SANDBOX/ps_output"
run_killer --bogus
assert_equals 1 "$LAST_EXIT_CODE" "Test 12: unknown option exits 1"

# Test 13: --json outputs valid JSON (auto-kill)
setup
printf "500 1 88.0 runaway\n" > "$TEST_SANDBOX/ps_output"
run_killer -t 50 --auto-kill --json
assert_equals 0 "$LAST_EXIT_CODE" "Test 13a: --json exits 0"
assert_contains "$LAST_STDOUT" '"outcome": "completed"' "Test 13b: json outcome completed"
assert_contains "$LAST_STDOUT" '"pid": 500' "Test 13c: json pid"

# Test 14: --json dry-run
setup
printf "500 1 88.0 runaway\n" > "$TEST_SANDBOX/ps_output"
run_killer --dry-run --json
assert_equals 0 "$LAST_EXIT_CODE" "Test 14a: --json dry-run exits 0"
assert_contains "$LAST_STDOUT" '"outcome": "dry-run"' "Test 14b: json dry-run outcome"

# Test 15: --json no candidates
setup
printf "1 0 1.0 init\n" > "$TEST_SANDBOX/ps_output"
run_killer -t 50 --json
assert_equals 0 "$LAST_EXIT_CODE" "Test 15a: --json no-candidates exits 0"
assert_contains "$LAST_STDOUT" '"outcome": "none"' "Test 15b: json none outcome"

# Test 16: --csv outputs header + row
setup
printf "500 1 88.0 runaway\n" > "$TEST_SANDBOX/ps_output"
run_killer -t 50 --auto-kill --csv
assert_equals 0 "$LAST_EXIT_CODE" "Test 16a: --csv exits 0"
assert_contains "$LAST_STDOUT" 'pid,pcpu,comm,action' "Test 16b: csv header"
assert_contains "$LAST_STDOUT" 'killed' "Test 16c: csv action"

# Test 17: --json and --csv mutually exclusive
setup
printf "500 1 88.0 runaway\n" > "$TEST_SANDBOX/ps_output"
run_killer --json --csv
assert_equals 1 "$LAST_EXIT_CODE" "Test 17: mutual exclusion exits 1"

# Test 18: --json kill failure -> partial
setup
printf "700 1 92.0 doomed\n" > "$TEST_SANDBOX/ps_output"
touch "$TEST_SANDBOX/kill_fail_700"
run_killer -t 50 --auto-kill --json
assert_equals 2 "$LAST_EXIT_CODE" "Test 18a: failure exits 2"
assert_contains "$LAST_STDOUT" '"outcome": "partial"' "Test 18b: json partial outcome"

# Test 19: pcpu that is not a plain non-negative number is skipped (fail-closed)
setup
printf '600 1 abc runaway\n610 1 12,3 commaproc\n620 1\n700 1 88.0 validproc\n' > "$TEST_SANDBOX/ps_output"
run_killer -t 50 --auto-kill
assert_equals 0 "$LAST_EXIT_CODE" "Test 19a: non-numeric pcpu run exits 0"
if [[ -f "$TEST_SANDBOX/killed_pids" ]]; then
    if grep -Eq '^(600|610|620)$' "$TEST_SANDBOX/killed_pids"; then
        printf "%b[FAIL]%b Test 19b: unparseable pcpu candidate was killed\n" "$RED" "$RESET" >&2; ((FAILED_TESTS++)) || true
    else
        printf "%b[PASS]%b Test 19b: unparseable pcpu candidates skipped\n" "$GREEN" "$RESET"; ((PASSED_TESTS++)) || true
    fi
    if grep -qx "700" "$TEST_SANDBOX/killed_pids"; then
        printf "%b[PASS]%b Test 19c: valid candidate still processed\n" "$GREEN" "$RESET"; ((PASSED_TESTS++)) || true
    else
        printf "%b[FAIL]%b Test 19c: valid candidate was not killed\n" "$RED" "$RESET" >&2; ((FAILED_TESTS++)) || true
    fi
else
    printf "%b[FAIL]%b Test 19b: no kill recorded\n" "$RED" "$RESET" >&2; ((FAILED_TESTS++)) || true
    printf "%b[FAIL]%b Test 19c: valid candidate was not killed\n" "$RED" "$RESET" >&2; ((FAILED_TESTS++)) || true
fi

# Test 20: pcpu carrying awk code must not execute (program injection attempt)
setup
# SC2016: ${IFS} must stay literal — sh expands it inside awk's system()
# shellcheck disable=SC2016
printf '600 1 0)+system("touch${IFS}%s/awk_pwned")+(0 injected\n700 1 88.0 validproc\n' "$TEST_SANDBOX" > "$TEST_SANDBOX/ps_output"
run_killer -t 50 --auto-kill
assert_equals 0 "$LAST_EXIT_CODE" "Test 20a: injection run exits 0"
if [[ -e "$TEST_SANDBOX/awk_pwned" ]]; then
    printf "%b[FAIL]%b Test 20b: awk program injection executed (marker created)\n" "$RED" "$RESET" >&2; ((FAILED_TESTS++)) || true
else
    printf "%b[PASS]%b Test 20b: awk program injection did not execute\n" "$GREEN" "$RESET"; ((PASSED_TESTS++)) || true
fi
if [[ -f "$TEST_SANDBOX/killed_pids" ]] && grep -qx "600" "$TEST_SANDBOX/killed_pids"; then
    printf "%b[FAIL]%b Test 20c: injected candidate was treated as killable\n" "$RED" "$RESET" >&2; ((FAILED_TESTS++)) || true
else
    printf "%b[PASS]%b Test 20c: injected candidate skipped\n" "$GREEN" "$RESET"; ((PASSED_TESTS++)) || true
fi

# Test 21: --json escapes quotes/backslashes in comm (auto-kill path)
setup
printf '%s\n' '600 1 88.0 we"ird\name' > "$TEST_SANDBOX/ps_output"
run_killer -t 50 --auto-kill --json
assert_equals 0 "$LAST_EXIT_CODE" "Test 21a: --json exits 0"
assert_contains "$LAST_STDOUT" '"comm": "we\"ird\\name"' "Test 21b: comm JSON-escaped"
assert_valid_json "Test 21c: --json output parses"

# Test 22: --dry-run --json escapes quotes/backslashes in comm (dry-run path)
setup
printf '%s\n' '600 1 88.0 we"ird\name' > "$TEST_SANDBOX/ps_output"
run_killer --dry-run --json
assert_equals 0 "$LAST_EXIT_CODE" "Test 22a: --dry-run --json exits 0"
assert_contains "$LAST_STDOUT" '"comm": "we\"ird\\name"' "Test 22b: comm JSON-escaped"
assert_valid_json "Test 22c: --dry-run --json output parses"

# Test 23: --csv doubles embedded quotes in comm (auto-kill path)
setup
printf '%s\n' '600 1 88.0 we"ird' > "$TEST_SANDBOX/ps_output"
run_killer -t 50 --auto-kill --csv
assert_equals 0 "$LAST_EXIT_CODE" "Test 23a: --csv exits 0"
assert_contains "$LAST_STDOUT" '"we""ird"' "Test 23b: embedded quote doubled in CSV"

# Test 24: --dry-run --csv doubles embedded quotes in comm (dry-run path)
setup
printf '%s\n' '600 1 88.0 we"ird' > "$TEST_SANDBOX/ps_output"
run_killer --dry-run --csv
assert_equals 0 "$LAST_EXIT_CODE" "Test 24a: --dry-run --csv exits 0"
assert_contains "$LAST_STDOUT" '"we""ird"' "Test 24b: embedded quote doubled in CSV"

# Test 25: comm with spaces is preserved in --json (pin)
setup
printf '%s\n' '600 1 88.0 Web Content' > "$TEST_SANDBOX/ps_output"
run_killer -t 50 --auto-kill --json
assert_equals 0 "$LAST_EXIT_CODE" "Test 25a: spaces-in-comm run exits 0"
assert_contains "$LAST_STDOUT" '"comm": "Web Content"' "Test 25b: spaces preserved"
assert_valid_json "Test 25c: output parses"

# Test 26: comm with a control character is \u00XX-escaped in --json
setup
printf '600 1 88.0 we\001ctrl\n' > "$TEST_SANDBOX/ps_output"
run_killer -t 50 --auto-kill --json
assert_equals 0 "$LAST_EXIT_CODE" "Test 26a: control-char comm exits 0"
assert_contains "$LAST_STDOUT" '"comm": "we\u0001ctrl"' "Test 26b: control char escaped"
assert_valid_json "Test 26c: output parses"

# Test 27: run the documented Lab 2 sandbox, never the old live examples.
setup
lab_doc="$SCRIPT_DIR/docs/labs/LAB2_AUTO_KILL_AND_FORCE.md"
lab_probe="$TEST_SANDBOX/lab2.sh"
lab_tmp="$TEST_SANDBOX/lab tmp"
mkdir -p "$lab_tmp/keep"
printf '%s\n' 'existing data' > "$lab_tmp/keep/audit.log"
awk '/^# lab2-isolated-example$/ { capture=1; next }
    capture && /^```$/ { exit }
    capture { print }' "$lab_doc" > "$lab_probe"
lab_status=0
: > "$TEST_SANDBOX/stdout.txt"
if [[ -s "$lab_probe" ]]; then
    (
        cd "$SCRIPT_DIR"
        TMPDIR="$lab_tmp" bash -c '
            set -e
            original_path=$PATH original_pwd=$PWD original_tmp=$TMPDIR
            # shellcheck disable=SC1090
            source "$1"
            [[ $PATH == "$original_path" && $PWD == "$original_pwd" && $TMPDIR == "$original_tmp" ]]
        ' bash "$lab_probe"
    ) > "$TEST_SANDBOX/stdout.txt" 2> "$TEST_SANDBOX/stderr.txt" || lab_status=$?
else
    lab_status=1
    printf '%s\n' 'Missing isolated Lab 2 block; did not run live examples.' \
        > "$TEST_SANDBOX/stderr.txt"
fi
lab_expected='pid,pcpu,comm,action
987654321,95.0,"lab-worker","would-kill"
pid,pcpu,comm,action
987654321,95.0,"lab-worker","killed"
pid,pcpu,comm,action
987654321,95.0,"lab-worker","killed"
Verified mock SIGTERM, SIGKILL, and audit entries.'
assert_equals 0 "$lab_status" "Test 27a: isolated Lab 2 exits 0"
assert_equals "$lab_expected" "$(< "$TEST_SANDBOX/stdout.txt")" \
    "Test 27b: Lab 2 previews, simulates, and verifies the audit"
assert_equals '' "$(< "$TEST_SANDBOX/stderr.txt")" "Test 27c: Lab 2 stderr is empty"
assert_equals "$lab_tmp/keep" "$(printf '%s\n' "$lab_tmp"/*)" \
    "Test 27d: Lab 2 removes only owned scratch"
assert_equals 'existing data' "$(< "$lab_tmp/keep/audit.log")" \
    "Test 27e: Lab 2 leaves the existing audit file alone"
# Test 28: prevent activation of the mock signal helper; no fallback is allowed.
mkdir "$TEST_SANDBOX/lab-fault-bin"
cat > "$TEST_SANDBOX/lab-fault-bin/chmod" <<'EOF'
#!/bin/bash
command -p chmod u+x bin/ps
EOF
chmod +x "$TEST_SANDBOX/lab-fault-bin/chmod"
lab_status=0
if [[ -s "$lab_probe" ]]; then
    (
        cd "$SCRIPT_DIR"
        PATH="$TEST_SANDBOX/lab-fault-bin:$PATH" TMPDIR="$lab_tmp" bash "$lab_probe"
    ) > "$TEST_SANDBOX/stdout.txt" 2> "$TEST_SANDBOX/stderr.txt" || lab_status=$?
fi
assert_equals 1 "$lab_status" "Test 28a: missing mock kill fails closed"
assert_equals '' "$(< "$TEST_SANDBOX/stdout.txt")" "Test 28b: no utility output on setup failure"
assert_equals 'Lab 2 requires both private process helpers.' "$(< "$TEST_SANDBOX/stderr.txt")" \
    "Test 28c: missing helper error"
assert_equals "$lab_tmp/keep" "$(printf '%s\n' "$lab_tmp"/*)" \
    "Test 28d: failed setup removes only owned scratch"
assert_equals 'existing data' "$(< "$lab_tmp/keep/audit.log")" \
    "Test 28e: failed setup leaves existing data alone"
assert_equals 'not called' "$(if [[ ! -e "$TEST_SANDBOX/killed_pids" ]]; then echo 'not called'; fi)" \
    "Test 28f: suite signal helper was never called"

# Test 29: trailing value-taking options fail cleanly with exit 1 (no unbound variable)
for flag in -t --threshold --audit-log; do
    setup
    run_killer "$flag"
    assert_equals 1 "$LAST_EXIT_CODE" "Test 29 ($flag): trailing missing value exits 1"
    assert_contains "$LAST_STDERR" "Error: Option '$flag' requires a value." \
        "Test 29 ($flag): stderr reports missing value"
    assert_equals "" "$LAST_STDOUT" "Test 29 ($flag): stdout is empty"
done

# Test 30: empty-string option values fail cleanly via require_value
for flag in -t --audit-log; do
    setup
    printf "1 0 1.0 init\n" > "$TEST_SANDBOX/ps_output"
    run_killer "$flag" ""
    assert_equals 1 "$LAST_EXIT_CODE" "Test 30 ($flag): empty value exits 1"
    assert_contains "$LAST_STDERR" "Error: Option '$flag' requires a value." \
        "Test 30 ($flag): stderr reports empty value"
    assert_equals "" "$LAST_STDOUT" "Test 30 ($flag): stdout is empty"
done

# Test 31: numeric zero threshold remains accepted
setup
printf "1 0 1.0 init\n" > "$TEST_SANDBOX/ps_output"
run_killer -t 0 --audit-log "$TEST_SANDBOX/audit31.log" --dry-run
assert_equals 0 "$LAST_EXIT_CODE" "Test 31: valid threshold 0 and audit-log succeed"

# Summary
echo ""
echo "========================================"
echo "Tests Passed: $PASSED_TESTS"
echo "Tests Failed: $FAILED_TESTS"
echo "========================================"

if [[ "$FAILED_TESTS" -gt 0 ]]; then exit 1; fi
exit 0
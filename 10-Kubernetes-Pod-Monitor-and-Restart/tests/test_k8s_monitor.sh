#!/bin/bash
# ==============================================================================
# Test Suite: test_k8s_monitor.sh
# ==============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
K8S_SCRIPT="$SCRIPT_DIR/k8s_monitor.sh"
TEST_SANDBOX="$(mktemp -d "/tmp/test_k8s_monitor.XXXXXX")"
FAKE_BIN="$TEST_SANDBOX/bin"
mkdir -p "$FAKE_BIN"

readonly RED='\033[0;31m'
readonly GREEN='\033[0;32m'
readonly RESET='\033[0m'

PASSED_TESTS=0
FAILED_TESTS=0

LAST_STDOUT=""
LAST_EXIT_CODE=0

# Fake kubectl: prints $TEST_SANDBOX/kubectl_pods for `get pods`, records deleted
# pods and args to $TEST_SANDBOX/kubectl_deleted / kubectl_delete_args, and fails
# for pods listed in $TEST_SANDBOX/kubectl_delete_fail.
cat > "$FAKE_BIN/kubectl" <<'EOF'
#!/bin/bash
if [[ "$1" == "get" && "$2" == "pods" ]]; then
    if [[ -f "$TEST_SANDBOX/kubectl_get_fail" ]]; then echo "Error from server (Forbidden): pods is forbidden" >&2; exit 1; fi
    if [[ -f "$TEST_SANDBOX/kubectl_pods" ]]; then
        cat "$TEST_SANDBOX/kubectl_pods"
    fi
    exit 0
fi
if [[ "$1" == "delete" && "$2" == "pod" ]]; then
    pod="$3"
    printf '%s %s\n' "$pod" "$*" >> "$TEST_SANDBOX/kubectl_delete_args" 2>/dev/null || true
    if [[ -f "$TEST_SANDBOX/kubectl_delete_fail" ]] && grep -qx "$pod" "$TEST_SANDBOX/kubectl_delete_fail" 2>/dev/null; then
        echo "error: not found" >&2
        exit 1
    fi
    echo "$pod" >> "$TEST_SANDBOX/kubectl_deleted" 2>/dev/null || true
    exit 0
fi
exit 0
EOF
chmod +x "$FAKE_BIN/kubectl"

export TEST_SANDBOX
export PATH="$FAKE_BIN:$PATH"

setup() {
    rm -f "$TEST_SANDBOX"/kubectl_pods "$TEST_SANDBOX"/kubectl_deleted \
          "$TEST_SANDBOX"/kubectl_delete_fail "$TEST_SANDBOX"/kubectl_delete_args \
          "$TEST_SANDBOX"/kubectl_get_fail "$TEST_SANDBOX"/stdout.txt "$TEST_SANDBOX"/stderr.txt
}

run_k8s() {
    local stdout_file="$TEST_SANDBOX/stdout.txt"
    local stderr_file="$TEST_SANDBOX/stderr.txt"
    local exit_code=0
    "$K8S_SCRIPT" "$@" >"$stdout_file" 2>"$stderr_file" || exit_code=$?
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

# ---------- tests ----------

# Test 1: help
setup
run_k8s -h
assert_equals 0 "$LAST_EXIT_CODE" "Test 1a: -h exits 0"
assert_contains "$LAST_STDOUT" "Usage" "Test 1b: help shows usage"

# Test 2: --help long form
setup
run_k8s --help
assert_equals 0 "$LAST_EXIT_CODE" "Test 2: --help exits 0"

# Test 3: kubectl missing -> exit 1 (skip if kubectl is available on the system)
setup
if command -v kubectl >/dev/null 2>&1; then
    printf "%b[SKIP]%b Test 3: kubectl present, skipping missing test\n" "$GREEN" "$RESET"
    ((PASSED_TESTS++)) || true
else
    set +e
    PATH="/usr/bin:/bin" "$K8S_SCRIPT" >/dev/null 2>&1
    rc=$?
    set -e
    if [[ "$rc" -eq 1 ]]; then
        printf "%b[PASS]%b Test 3: kubectl missing exits 1\n" "$GREEN" "$RESET"; ((PASSED_TESTS++)) || true
    else
        printf "%b[FAIL]%b Test 3: kubectl missing exits 1 (got %s)\n" "$RED" "$RESET" "$rc" >&2; ((FAILED_TESTS++)) || true
    fi
fi

# Test 4: invalid namespace (empty)
setup
run_k8s -n ""
assert_equals 1 "$LAST_EXIT_CODE" "Test 4: empty namespace exits 1"

# Test 5: invalid namespace (bad chars)
setup
run_k8s -n "Bad Name"
assert_equals 1 "$LAST_EXIT_CODE" "Test 5: bad namespace exits 1"

# Test 6: invalid label (empty)
setup
run_k8s -l ""
assert_equals 1 "$LAST_EXIT_CODE" "Test 6: empty label exits 1"

# Test 7: invalid threshold (negative)
setup
run_k8s -r -1
assert_equals 1 "$LAST_EXIT_CODE" "Test 7: negative threshold exits 1"

# Test 8: invalid threshold (non-numeric)
setup
run_k8s -r abc
assert_equals 1 "$LAST_EXIT_CODE" "Test 8: non-numeric threshold exits 1"

# Test 9: dry-run exits 0, no deletion
setup
printf 'pod-a|Running|5,\npod-b|Running|1,\n' > "$TEST_SANDBOX/kubectl_pods"
run_k8s --dry-run
assert_equals 0 "$LAST_EXIT_CODE" "Test 9a: dry-run exits 0"
assert_contains "$LAST_STDOUT" "Dry run" "Test 9b: dry-run label"
assert_contains "$LAST_STDOUT" "would delete" "Test 9c: would delete shown"
# ensure no delete happened
if [[ -f "$TEST_SANDBOX/kubectl_deleted" ]]; then
    printf "%b[FAIL]%b Test 9d: delete happened during dry-run\n" "$RED" "$RESET" >&2; ((FAILED_TESTS++)) || true
else
    printf "%b[PASS]%b Test 9d: no delete during dry-run\n" "$GREEN" "$RESET"; ((PASSED_TESTS++)) || true
fi

# Test 10: no pods found -> exit 0
setup
printf '' > "$TEST_SANDBOX/kubectl_pods"
run_k8s
assert_equals 0 "$LAST_EXIT_CODE" "Test 10a: no pods exits 0"
assert_contains "$LAST_STDOUT" "No pods found" "Test 10b: no pods message"

# Test 11: healthy (no pod exceeds threshold) -> exit 0, no deletes
setup
printf 'pod-a|Running|1,\npod-b|Running|2,\n' > "$TEST_SANDBOX/kubectl_pods"
run_k8s -r 3
assert_equals 0 "$LAST_EXIT_CODE" "Test 11a: below threshold exits 0"
assert_contains "$LAST_STDOUT" "kept (below threshold)" "Test 11b: kept message"

# Test 12: threshold exceeded -> delete, exit 0
setup
printf 'pod-a|Running|5,\npod-b|Running|1,\n' > "$TEST_SANDBOX/kubectl_pods"
run_k8s -r 3
assert_equals 0 "$LAST_EXIT_CODE" "Test 12a: delete success exits 0"
assert_contains "$LAST_STDOUT" "-> deleted" "Test 12b: deleted message"
assert_contains "$LAST_STDOUT" "Deleted: 1" "Test 12c: deleted count"

# Test 13: multi-container restart sum (3+2=5 > 3 -> delete)
setup
printf 'pod-a|Running|3,2,\n' > "$TEST_SANDBOX/kubectl_pods"
run_k8s -r 3
assert_equals 0 "$LAST_EXIT_CODE" "Test 13a: multi-container sum exits 0"
assert_contains "$LAST_STDOUT" "-> deleted" "Test 13b: deleted (sum 5 > 3)"

# Test 14: delete failure -> exit 2
setup
printf 'pod-a|Running|5,\n' > "$TEST_SANDBOX/kubectl_pods"
echo "pod-a" > "$TEST_SANDBOX/kubectl_delete_fail"
run_k8s
assert_equals 2 "$LAST_EXIT_CODE" "Test 14a: delete failure exits 2"
assert_contains "$LAST_STDOUT" "delete FAILED" "Test 14b: failed message"

# Test 15: audit log
setup
printf 'pod-a|Running|5,\n' > "$TEST_SANDBOX/kubectl_pods"
audit="$TEST_SANDBOX/audit.log"
run_k8s --audit-log "$audit"
assert_equals 0 "$LAST_EXIT_CODE" "Test 15a: audit run exits 0"
assert_file_exists "$audit" "Test 15b: audit file created"
assert_contains "$(cat "$audit")" "outcome=success" "Test 15c: audit outcome success"

# Test 16: audit log dry-run
setup
printf 'pod-a|Running|5,\n' > "$TEST_SANDBOX/kubectl_pods"
audit="$TEST_SANDBOX/audit2.log"
run_k8s --dry-run --audit-log "$audit"
assert_equals 0 "$LAST_EXIT_CODE" "Test 16a: audit dry-run exits 0"
assert_file_exists "$audit" "Test 16b: audit file created on dry-run"
assert_contains "$(cat "$audit")" "outcome=dry-run" "Test 16c: audit outcome dry-run"

# Test 17: force flag passes --grace-period=0 --force
setup
printf 'pod-a|Running|5,\n' > "$TEST_SANDBOX/kubectl_pods"
rm -f "$TEST_SANDBOX/kubectl_delete_args"
run_k8s --force
assert_equals 0 "$LAST_EXIT_CODE" "Test 17a: force run exits 0"
if grep -q -- "--grace-period=0" "$TEST_SANDBOX/kubectl_delete_args" 2>/dev/null; then
    printf "%b[PASS]%b Test 17b: force passes grace-period=0\n" "$GREEN" "$RESET"; ((PASSED_TESTS++)) || true
else
    printf "%b[FAIL]%b Test 17b: force did not pass grace-period=0\n" "$RED" "$RESET" >&2; ((FAILED_TESTS++)) || true
fi

# Test 18: verbose prints diagnostic
setup
printf 'pod-a|Running|5,\n' > "$TEST_SANDBOX/kubectl_pods"
run_k8s -v
assert_equals 0 "$LAST_EXIT_CODE" "Test 18a: verbose exits 0"
assert_contains "$LAST_STDOUT" "Querying pods" "Test 18b: verbose diagnostic"

# Test 19: custom namespace/selector
setup
printf 'pod-a|Running|5,\n' > "$TEST_SANDBOX/kubectl_pods"
run_k8s -n kube-system -l app=api -r 2
assert_equals 0 "$LAST_EXIT_CODE" "Test 19: custom flags exit 0"

# Test 20: unknown option exits 1
setup
run_k8s --bogus
assert_equals 1 "$LAST_EXIT_CODE" "Test 20: unknown option exits 1"

# Test 21: --json outputs JSON
setup
printf 'pod-a|Running|5,\npod-b|Running|1,\n' > "$TEST_SANDBOX/kubectl_pods"
run_k8s --json
assert_equals 0 "$LAST_EXIT_CODE" "Test 21a: --json exits 0"
assert_contains "$LAST_STDOUT" '"outcome": "success"' "Test 21b: json outcome success"
assert_contains "$LAST_STDOUT" '"action": "deleted"' "Test 21c: json deleted action"

# Test 22: --csv outputs header + rows
setup
printf 'pod-a|Running|5,\npod-b|Running|1,\n' > "$TEST_SANDBOX/kubectl_pods"
run_k8s --csv
assert_equals 0 "$LAST_EXIT_CODE" "Test 22a: --csv exits 0"
assert_contains "$LAST_STDOUT" 'namespace,label,threshold' "Test 22b: csv header"
assert_contains "$LAST_STDOUT" '"deleted"' "Test 22c: csv deleted"

# Test 23: --json dry-run
setup
printf 'pod-a|Running|5,\n' > "$TEST_SANDBOX/kubectl_pods"
run_k8s --dry-run --json
assert_equals 0 "$LAST_EXIT_CODE" "Test 23a: --json dry-run exits 0"
assert_contains "$LAST_STDOUT" '"outcome": "dry-run"' "Test 23b: json dry-run outcome"

# Test 24: mutual exclusion
setup
run_k8s --json --csv
assert_equals 1 "$LAST_EXIT_CODE" "Test 24: mutual exclusion exits 1"

# Tests 25–26: execute the published Lab 2 block, not a copy of it.
setup
lab="$SCRIPT_DIR/docs/labs/LAB2_THRESHOLD_AND_DELETION.md"
lab_script="$TEST_SANDBOX/lab2.sh"
lab_stdout="$TEST_SANDBOX/stdout.txt"
lab_stderr="$TEST_SANDBOX/stderr.txt"

run_lab2() (
    cd "$SCRIPT_DIR" || exit 1
    # The child shell can invoke this only if the lab leaks the inherited environment.
    # SC2329 (0.11+) and SC2317 (distro 0.10) both flag this indirectly-invoked function.
    # shellcheck disable=SC2317,SC2329
    kubectl() {
        printf '%s\n' "$*" >> "$TEST_SANDBOX/lab2_inherited_calls"
        return 1
    }
    export -f kubectl
    bash "$lab_script"
)

lab_extract_rc=0
awk '/^```bash$/ { blocks++; in_bash=1; next }
     /^```$/ { in_bash=0 }
     in_bash { print }
     END { if (blocks != 1 || in_bash) exit 1 }' "$lab" > "$lab_script" || lab_extract_rc=$?
assert_equals 0 "$lab_extract_rc" "Test 25a: Lab 2 has one complete executable Bash block"
if [[ "$lab_extract_rc" == 0 ]]; then
    lab_rc=0
    : > "$TEST_SANDBOX/lab2_inherited_calls"
    run_lab2 > "$lab_stdout" 2> "$lab_stderr" || lab_rc=$?
    assert_equals 0 "$lab_rc" "Test 25b: Lab 2 verifies both scenarios"
    assert_equals "" "$(cat "$lab_stderr")" "Test 25c: Lab 2 has no stderr in either scenario"
    lab_result=$(sed $'s/\033\\[[0-9;]*m//g' "$lab_stdout" | awk '
        /^(success|failure|Monitor exit:|Fake delete attempts:|delete pod|  pod-|    ->|Pods:)/
        /^    Restarts:|^Monitoring check completed\.|^Partial failure\./')
    assert_equals "$(cat <<'EXPECTED'
success
  pod-below
    Restarts: 2
    -> kept (below threshold)
  pod-equal
    Restarts: 3
    -> kept (below threshold)
  pod-above
    Restarts: 5
    -> deleted
Pods: 3  Deleted: 1  Failed: 0
Monitoring check completed.
Monitor exit: 0
Fake delete attempts:
delete pod pod-above -n lab-demo
failure
  pod-below
    Restarts: 2
    -> kept (below threshold)
  pod-equal
    Restarts: 3
    -> kept (below threshold)
  pod-above
    Restarts: 5
    -> delete FAILED
Pods: 3  Deleted: 0  Failed: 1
Partial failure.
Monitor exit: 2
Fake delete attempts:
delete pod pod-above -n lab-demo
EXPECTED
)" "$lab_result" "Test 25d: exact pod decisions, summaries, exit codes and fake attempts"
    assert_equals "" "$(cat "$TEST_SANDBOX/lab2_inherited_calls")" \
        "Test 25e: lab ignores an inherited kubectl function"

    # Hide the fake before startup; the monitor must not fall back to the suite's fake.
    lab_rc=0
    (
        # Invoked by the child shell when it tries to finish setting up the fake.
        # SC2329 (0.11+) and SC2317 (distro 0.10) both flag this indirectly-invoked function.
        # shellcheck disable=SC2317,SC2329
        chmod() { mv "$2" "$2.disabled"; }
        export -f chmod
        run_lab2
    ) > "$lab_stdout" 2> "$lab_stderr" || lab_rc=$?
    assert_equals 1 "$lab_rc" "Test 26a: lab cannot proceed without its own fake"
    assert_equals $'\nsuccess\nMonitor exit: 1\nFake delete attempts:' "$(cat "$lab_stdout")" \
        "Test 26b: the missing fake prevents any delete attempts"
    assert_equals $'kubectl not found on PATH\nUnexpected result: success' \
        "$(sed $'s/\033\\[[0-9;]*m//g' "$lab_stderr")" "Test 26c: missing fake diagnostic"
    assert_equals "" "$(cat "$TEST_SANDBOX/lab2_inherited_calls")" \
        "Test 26d: missing fake never invokes inherited kubectl"

    # An invalid PATH entry must be rejected before any client can run.
    lab_tools="$TEST_SANDBOX/lab2-tools"
    mkdir -p "$lab_tools" "$lab_tools:scratch"
    export LAB2_COLON_CALLS="$TEST_SANDBOX/lab2_colon_calls"
    : > "$LAB2_COLON_CALLS"
    printf '#!/bin/bash\nprintf "called\\n" >> %q\nexit 1\n' "$LAB2_COLON_CALLS" \
        > "$lab_tools/kubectl"
    chmod +x "$lab_tools/kubectl"
    lab_rc=0
    (cd "$SCRIPT_DIR" && TMPDIR="$lab_tools:scratch" bash "$lab_script") \
        > "$lab_stdout" 2> "$lab_stderr" || lab_rc=$?
    assert_equals 1 "$lab_rc" "Test 27a: Lab 2 rejects a colon in its temporary path"
    assert_equals "" "$(<"$lab_stdout")" "Test 27b: rejected path has no stdout"
    assert_equals "Lab 2 needs a temporary directory path without ':'." \
        "$(<"$lab_stderr")" "Test 27c: rejected path diagnostic"
    assert_equals "" "$(<"$LAB2_COLON_CALLS")" "Test 27d: rejected path never invokes kubectl"
    assert_equals "" "$(ls -A "$lab_tools:scratch")" "Test 27e: rejected path stays empty"
fi

# Test 28: execute only the isolated, published Lab 3 block.
setup
lab3_script="$TEST_SANDBOX/lab3.sh"
lab3_rc=0
awk '/^```bash$/ { blocks++; active=1; next }
     /^```$/ { active=0 }
     active { print }
     END { if (blocks != 1 || active) exit 1 }' \
    "$SCRIPT_DIR/docs/labs/LAB3_GUARDRAILS_AND_EXIT_CODES.md" > "$lab3_script" || lab3_rc=$?
assert_equals 0 "$lab3_rc" "Test 28a: Lab 3 has one complete isolated Bash block"
if [[ "$lab3_rc" == 0 ]]; then
    lab3_tmp="$TEST_SANDBOX/lab3 scratch"
    mkdir -p "$lab3_tmp"
    printf 'preserve\n' > "$lab3_tmp/existing"
    lab3_rc=0
    (cd "$SCRIPT_DIR" && TMPDIR="$lab3_tmp" bash "$lab3_script") \
        > "$TEST_SANDBOX/stdout.txt" 2> "$TEST_SANDBOX/stderr.txt" || lab3_rc=$?
    assert_equals 0 "$lab3_rc" "Test 28b: published guardrail and audit checks pass"
    assert_equals $'empty namespace: exit 1\nnegative threshold: exit 1\nempty selector: exit 1\naudit dry-run: exit 0; pods=1 deleted=0 outcome=dry-run\nLab 3 passed.' \
        "$(cat "$TEST_SANDBOX/stdout.txt")" "Test 28c: exact Lab 3 result"
    assert_equals "" "$(cat "$TEST_SANDBOX/stderr.txt")" "Test 28d: no unexpected stderr"
    assert_equals existing "$(ls -A "$lab3_tmp")" "Test 28e: only owned scratch removed"
    assert_equals preserve "$(cat "$lab3_tmp/existing")" "Test 28f: existing data unchanged"

    # Setup loss must fail before the monitor can use a caller-provided client.
    lab3_rc=0
    (
        # shellcheck disable=SC2317,SC2329
        chmod() { rm -f -- "$2"; }
        # shellcheck disable=SC2317,SC2329
        kubectl() { printf 'fallback\n' >> "$TEST_SANDBOX/lab3_fallback"; }
        export -f chmod kubectl
        cd "$SCRIPT_DIR"
        TMPDIR="$lab3_tmp" bash "$lab3_script"
    ) > "$TEST_SANDBOX/stdout.txt" 2> "$TEST_SANDBOX/stderr.txt" || lab3_rc=$?
    assert_equals 1 "$lab3_rc" "Test 29a: missing fake fails closed"
    assert_equals "" "$(cat "$TEST_SANDBOX/stdout.txt")" "Test 29b: no monitor output"
    assert_equals 'Lab 3 fake client or date helper is unavailable.' \
        "$(cat "$TEST_SANDBOX/stderr.txt")" "Test 29c: missing fake diagnostic"
    assert_equals no "$([[ -e "$TEST_SANDBOX/lab3_fallback" ]] && echo yes || echo no)" \
        "Test 29d: inherited client never invoked"
    assert_equals existing "$(ls -A "$lab3_tmp")" "Test 29e: failed setup cleans owned scratch"

    mkdir "$lab3_tmp:colon"
    lab3_rc=0
    (cd "$SCRIPT_DIR" && TMPDIR="$lab3_tmp:colon" bash "$lab3_script") \
        > "$TEST_SANDBOX/stdout.txt" 2> "$TEST_SANDBOX/stderr.txt" || lab3_rc=$?
    assert_equals 1 "$lab3_rc" "Test 30a: colon path rejected"
    assert_equals "" "$(cat "$TEST_SANDBOX/stdout.txt")" "Test 30b: rejected path has no stdout"
    assert_equals "Lab 3 needs a temporary directory path without ':'." \
        "$(cat "$TEST_SANDBOX/stderr.txt")" "Test 30c: rejected path diagnostic"
    assert_equals "" "$(ls -A "$lab3_tmp:colon")" "Test 30d: rejected path cleaned"
fi

# Test 31: kubectl get pods failure fails closed with exit 2 (never reports no-pods)
setup; touch "$TEST_SANDBOX/kubectl_get_fail"; run_k8s --json
assert_equals 2 "$LAST_EXIT_CODE" "Test 31a: kubectl get failure exits 2 in --json"
assert_contains "$LAST_STDERR" "Forbidden" "Test 31b: kubectl stderr surfaced"
assert_equals "no" "$([[ "$LAST_STDOUT" == *no-pods* ]] && echo yes || echo no)" "Test 31c: no bogus no-pods emitted"

# ---------- summary ----------
echo ""
echo "========================================"
echo "Tests Passed: $PASSED_TESTS"
echo "Tests Failed: $FAILED_TESTS"
echo "========================================"

rm -rf "$TEST_SANDBOX"

if [[ "$FAILED_TESTS" -gt 0 ]]; then
    exit 1
fi
exit 0

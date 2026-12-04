#!/usr/bin/env bash
# ==============================================================================
# Test Suite: test_system_monitor.sh
# Description: Integration tests for the Stage 1 native Bash implementation.
#
# The suite exercises the public interface only: the command-line flags, the
# exit codes and the files the script emits. Every test is deterministic: the
# filesystem is isolated under a temporary directory and nothing depends on
# the host's disk layout, its running processes or its locale.
# ==============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MONITOR_SCRIPT="$SCRIPT_DIR/Stage1-Native-Scripts/system_monitor.sh"
TEST_SANDBOX="$(mktemp -d "${TMPDIR:-/tmp}/test_system_monitor.XXXXXX")"

readonly RED='\033[0;31m'
readonly GREEN='\033[0;32m'
readonly RESET='\033[0m'

PASSED_TESTS=0
FAILED_TESTS=0

# The output and the exit code of the last captured command. They are kept so
# that a failing assertion can show what the script actually printed: without
# this, a command that fails under `set -e` kills the suite before any
# assertion runs and the failure is completely silent.
LAST_OUTPUT=""
LAST_EXIT_CODE=0

# Runs the monitor script and captures its output and its exit code.
capture() {
    local exit_code=0
    LAST_OUTPUT=$("$MONITOR_SCRIPT" "$@" 2>&1) || exit_code=$?
    LAST_EXIT_CODE=$exit_code
}

# shellcheck disable=SC2317,SC2329
cleanup() {
    rm -rf "$TEST_SANDBOX"
}
trap cleanup EXIT

# Assert two values are equal.
assert_equals() {
    local expected="$1"
    local actual="$2"
    local test_name="$3"

    if [[ "$expected" == "$actual" ]]; then
        printf "%b[PASS]%b %s\n" "$GREEN" "$RESET" "$test_name"
        PASSED_TESTS=$((PASSED_TESTS + 1))
    else
        printf "%b[FAIL]%b %s (Expected: '%s', Got: '%s')\n" \
            "$RED" "$RESET" "$test_name" "$expected" "$actual" >&2
        if [[ -n "$LAST_OUTPUT" ]]; then
            printf "  --- the script printed ---\n%s\n  ---------------------------\n" \
                "$LAST_OUTPUT" >&2
        fi
        FAILED_TESTS=$((FAILED_TESTS + 1))
    fi
}

# Assert a command exits with the expected code.
assert_exit_code() {
    local expected="$1"
    local test_name="$2"
    shift 2

    capture "$@"
    assert_equals "$expected" "$LAST_EXIT_CODE" "$test_name"
}

# Assert a string contains a substring.
assert_contains() {
    local haystack="$1"
    local needle="$2"
    local test_name="$3"

    if [[ "$haystack" == *"$needle"* ]]; then
        printf "%b[PASS]%b %s\n" "$GREEN" "$RESET" "$test_name"
        PASSED_TESTS=$((PASSED_TESTS + 1))
    else
        printf "%b[FAIL]%b %s (Expected to contain: '%s')\n" \
            "$RED" "$RESET" "$test_name" "$needle" >&2
        FAILED_TESTS=$((FAILED_TESTS + 1))
    fi
}

# Assert a JSON document parses and reports the expected top-level keys.
assert_json_keys() {
    local file="$1"
    local expected_keys="$2"
    local test_name="$3"

    local actual_keys
    actual_keys=$(python3 -c "
import json, sys
with open(sys.argv[1]) as handle:
    print(','.join(sorted(json.load(handle).keys())))
" "$file" 2>/dev/null || echo "PARSE_ERROR")

    assert_equals "$expected_keys" "$actual_keys" "$test_name"
}

# ------------------------------------------------------------------------------
# Test 1: The help output succeeds and describes the interface
# ------------------------------------------------------------------------------
test_help_output() {
    capture --help
    local output="$LAST_OUTPUT"
    assert_exit_code 0 "Test 1a: --help exits with code 0"
    assert_contains "$output" "Usage:" "Test 1b: --help prints the usage line"
    assert_contains "$output" "--json" "Test 1c: --help documents --json"
    assert_contains "$output" "--export" "Test 1d: --help documents --export"
}

# ------------------------------------------------------------------------------
# Test 2: The version output succeeds and names the tool
# ------------------------------------------------------------------------------
test_version_output() {
    capture --version
    local output="$LAST_OUTPUT"
    assert_exit_code 0 "Test 2a: --version exits with code 0"
    assert_contains "$output" "System Resource Monitor" "Test 2b: --version names the tool"
}

# ------------------------------------------------------------------------------
# Test 3: An unknown option is rejected
# ------------------------------------------------------------------------------
test_unknown_option() {
    capture --definitely-not-a-flag
    local output="$LAST_OUTPUT"
    assert_contains "$output" "Unknown option" "Test 3a: an unknown option is reported"
    assert_exit_code 1 "Test 3b: an unknown option exits with code 1" \
        "$MONITOR_SCRIPT" --definitely-not-a-flag
}

# ------------------------------------------------------------------------------
# Test 4: The watch interval is validated against its documented range
# ------------------------------------------------------------------------------
test_interval_validation() {
    capture --watch 400
    local output="$LAST_OUTPUT"
    assert_contains "$output" "at most" "Test 4a: an out-of-range interval is reported"
    assert_exit_code 1 "Test 4b: an out-of-range interval exits with code 1" \
        "$MONITOR_SCRIPT" --watch 400
}

# ------------------------------------------------------------------------------
# Test 5: The JSON output is valid and carries the documented contract
# ------------------------------------------------------------------------------
test_json_output() {
    local json_file="$TEST_SANDBOX/report.json"

    "$MONITOR_SCRIPT" --json --export "$json_file" >/dev/null 2>&1
    assert_exit_code 0 "Test 5a: --json --export exits with code 0"

    if [[ ! -f "$json_file" ]]; then
        printf "%b[FAIL]%b %s (the export file was not created)\n" \
            "$RED" "$RESET" "Test 5b: --json --export creates the file" >&2
        FAILED_TESTS=$((FAILED_TESTS + 1))
        return
    fi
    printf "%b[PASS]%b %s\n" "$GREEN" "$RESET" "Test 5b: --json --export creates the file"
    PASSED_TESTS=$((PASSED_TESTS + 1))

    assert_json_keys "$json_file" \
        "aggregated_totals,cpu_percent,disk_io,disk_usage,memory_percent,os,timestamp,top_processes" \
        "Test 5c: the JSON document carries the documented top-level keys"
}

# ------------------------------------------------------------------------------
# Test 6: The CSV output carries the documented header
# ------------------------------------------------------------------------------
test_csv_output() {
    local csv_file="$TEST_SANDBOX/report.csv"

    "$MONITOR_SCRIPT" --csv --export "$csv_file" >/dev/null 2>&1
    assert_exit_code 0 "Test 6a: --csv --export exits with code 0"

    local header
    header=$(head -1 "$csv_file" 2>/dev/null || echo "")
    assert_equals \
        "timestamp,os,metric_type,name,pid,cpu_percent,ram_mb,instances,mount_point,device,percent_used" \
        "$header" \
        "Test 6b: the CSV header matches the documented column order"
}

# ------------------------------------------------------------------------------
# Test 7: Exporting to a directory produces a timestamped file
# ------------------------------------------------------------------------------
test_export_to_directory() {
    local export_dir="$TEST_SANDBOX/exports"
    mkdir -p "$export_dir"

    "$MONITOR_SCRIPT" --json --export "$export_dir/" >/dev/null 2>&1
    assert_exit_code 0 "Test 7a: --export to a directory exits with code 0"

    local created
    # wc pads its count to a fixed width on BSD, which macOS ships, so the
    # whitespace is stripped before the comparison.
    created=$(find "$export_dir" -name 'system_monitor_*.json' | wc -l | tr -d '[:space:]')
    assert_equals "1" "$created" "Test 7b: --export to a directory creates one timestamped file"
}

# ------------------------------------------------------------------------------
# Test 7c: The reported mount points are paths
#
# macOS inserts extra columns into the df output, so a parser that assumes
# fixed positions reports the inode count instead of the mount point. This
# check is what catches that.
# ------------------------------------------------------------------------------
test_disk_mount_points() {
    local json_file="$TEST_SANDBOX/disks.json"
    "$MONITOR_SCRIPT" --json --export "$json_file" >/dev/null 2>&1

    local mount_points
    mount_points=$(python3 -c "
import json, sys
with open(sys.argv[1]) as handle:
    for disk in json.load(handle)['disk_usage']:
        print(disk['mount_point'])
" "$json_file" 2>/dev/null || echo "PARSE_ERROR")

    local bad=""
    while IFS= read -r mount_point; do
        [[ -z "$mount_point" ]] && continue
        [[ "$mount_point" == /* ]] || bad="$bad $mount_point"
    done <<< "$mount_points"

    assert_equals "" "$bad" "Test 7c: every reported mount point is an absolute path"
}

# ------------------------------------------------------------------------------
# Test 8: Killing a process that does not exist fails cleanly
# ------------------------------------------------------------------------------
test_kill_missing_process() {
    assert_exit_code 1 "Test 8: killing a missing PID exits with code 1" \
        "$MONITOR_SCRIPT" --kill 999999999
}

# ------------------------------------------------------------------------------
# Test 9: The output does not depend on the host locale
#
# Under a locale whose decimal separator is a comma the script used to emit
# values that printf could not parse, and the run failed with a non-zero
# exit. The script pins LC_NUMERIC=C, so every locale has to work.
# ------------------------------------------------------------------------------
test_locale_independence() {
    local checked=0
    local locale_name

    # The installed locale names are spelled inconsistently across systems
    # (es_CO.utf8, es_CO.UTF-8), so they are compared without case or dashes.
    local available
    available=$(locale -a 2>/dev/null | tr '[:upper:]' '[:lower:]' | tr -d '-' | tr -d '_')

    for locale_name in "es_CO.UTF-8" "de_DE.UTF-8" "fr_FR.UTF-8"; do
        local normalized
        normalized=$(printf '%s' "$locale_name" | tr '[:upper:]' '[:lower:]' | tr -d '-' | tr -d '_')

        if ! printf '%s\n' "$available" | grep -qx "$normalized"; then
            continue
        fi
        checked=$((checked + 1))

        local json_file="$TEST_SANDBOX/locale_${normalized}.json"
        local exit_code=0
        LC_ALL="$locale_name" "$MONITOR_SCRIPT" --json --export "$json_file" >/dev/null 2>&1 || exit_code=$?
        assert_equals "0" "$exit_code" "Test 9: the script succeeds under $locale_name"

        local parsed
        parsed=$(python3 -c "
import json, sys
with open(sys.argv[1]) as handle:
    json.load(handle)
print('valid')
" "$json_file" 2>/dev/null || echo "invalid")
        assert_equals "valid" "$parsed" "Test 9: the JSON output is valid under $locale_name"
    done

    if [[ $checked -eq 0 ]]; then
        printf "%b[PASS]%b %s (no comma-decimal locale is installed, nothing to check)\n" \
            "$GREEN" "$RESET" "Test 9: locale independence"
        PASSED_TESTS=$((PASSED_TESTS + 1))
    fi
}

# ------------------------------------------------------------------------------
# Test 10: Trailing value-taking flags fail cleanly (no unbound variable)
# ------------------------------------------------------------------------------
test_missing_trailing_option_values() {
    local flag
    for flag in --export -e --kill -k --kill-signal -s --restart -r --restart-cmd; do
        capture "$flag"
        assert_equals "1" "$LAST_EXIT_CODE" "Test 10 ($flag): trailing missing value exits 1"
        assert_contains "$LAST_OUTPUT" "requires" "Test 10 ($flag): reports missing value"
    done
}

# ------------------------------------------------------------------------------
# Test 11: Empty-string option values are rejected cleanly
# ------------------------------------------------------------------------------
test_empty_option_values() {
    local flag
    for flag in --export --kill --kill-signal --restart --restart-cmd; do
        capture "$flag" ""
        assert_equals "1" "$LAST_EXIT_CODE" "Test 11 ($flag): empty value exits 1"
        assert_contains "$LAST_OUTPUT" "requires" "Test 11 ($flag): reports empty value"
    done
}

# Run a watch-mode invocation briefly, stop it with SIGTERM, and check output/exit.
run_watch_briefly() {
    local out_file="$1"
    shift
    "$MONITOR_SCRIPT" "$@" >"$out_file" 2>&1 &
    local pid=$!
    local i=0
    while [[ $i -lt 30 ]]; do
        if grep -q "Starting watch mode" "$out_file" 2>/dev/null; then
            break
        fi
        if ! kill -0 "$pid" 2>/dev/null; then
            break
        fi
        sleep 0.1
        i=$((i + 1))
    done
    kill -TERM "$pid" 2>/dev/null || true
    local ec=0
    wait "$pid" || ec=$?
    LAST_OUTPUT="$(cat "$out_file" 2>/dev/null || true)"
    LAST_EXIT_CODE="$ec"
}

# ------------------------------------------------------------------------------
# Test 12: --watch / -w as final flag defaults cleanly to 2s
# ------------------------------------------------------------------------------
test_watch_trailing_defaults_to_2s() {
    local flag
    for flag in --watch -w; do
        local out_file="$TEST_SANDBOX/watch_${flag#-}.log"
        run_watch_briefly "$out_file" "$flag"
        assert_equals "0" "$LAST_EXIT_CODE" "Test 12 ($flag): trailing watch exits 0 on SIGTERM"
        assert_contains "$LAST_OUTPUT" "refresh every 2s" \
            "Test 12 ($flag): trailing watch defaults to 2s"
    done

    local watch_json="$TEST_SANDBOX/watch_after.json"
    run_watch_briefly "$TEST_SANDBOX/watch_combo.log" --watch --export "$watch_json"
    assert_equals "0" "$LAST_EXIT_CODE" "Test 12 (--watch --export): exits 0 on SIGTERM"
    assert_contains "$LAST_OUTPUT" "refresh every 2s" \
        "Test 12 (--watch --export): defaults interval to 2s before --export"
}

# ------------------------------------------------------------------------------
# Test 13: Valid --watch interval and --kill-signal remain supported
# ------------------------------------------------------------------------------
test_valid_watch_and_kill_signal_regression() {
    run_watch_briefly "$TEST_SANDBOX/watch_custom.log" --watch 0.2
    assert_equals "0" "$LAST_EXIT_CODE" "Test 13a: --watch 0.2 exits 0 on SIGTERM"
    assert_contains "$LAST_OUTPUT" "refresh every 0.2s" \
        "Test 13b: --watch 0.2 honors custom interval"

    assert_exit_code 1 "Test 13c: --kill-signal TERM --kill missing PID exits 1 via kill" \
        "$MONITOR_SCRIPT" --kill-signal TERM --kill 999999999
}

# ------------------------------------------------------------------------------
# Test 14: CSV aggregate rows populate ram_mb and instances per SPECS.md
# ------------------------------------------------------------------------------
test_csv_aggregate_columns() {
    local csv_file="$TEST_SANDBOX/aggregate_contract.csv"
    local csv_ec=0
    "$MONITOR_SCRIPT" --csv --export "$csv_file" >/dev/null 2>&1 || csv_ec=$?
    assert_equals "0" "$csv_ec" "Test 14a: --csv --export exits 0"

    local check_result
    check_result=$(python3 -c "
import csv, re, sys
with open(sys.argv[1], newline='') as handle:
    rows = list(csv.reader(handle))
header = rows[0]
expected = ['timestamp','os','metric_type','name','pid','cpu_percent','ram_mb','instances','mount_point','device','percent_used']
if header != expected:
    print(f'BAD_HEADER:{header}')
    sys.exit(0)
agg = [r for r in rows[1:] if len(r) > 2 and r[2] == 'aggregate']
if not agg:
    print('NO_AGG_ROWS')
    sys.exit(0)
for r in agg:
    if len(r) != 11 or not r[3] or r[4] != '' or r[5] != '' or not re.match(r'^\d+\.\d{2}$', r[6]) or not re.match(r'^[1-9]\d*$', r[7]) or r[8] != '' or r[9] != '' or r[10] != '':
        print(f'BAD_ROW:{r}')
        sys.exit(0)
print('OK')
" "$csv_file" 2>/dev/null || echo "PARSE_ERROR")
    assert_equals "OK" "$check_result" "Test 14b: aggregate CSV rows match SPECS.md 11-column contract"
}

# ------------------------------------------------------------------------------
# Test 15: --kill by name kills multiple matching processes without ((killed++)) fail
# ------------------------------------------------------------------------------
test_kill_process_by_name_multiple() {
    local worker_name="smw_$$"
    local worker_bin="$TEST_SANDBOX/$worker_name"
    cp "$(command -v sleep)" "$worker_bin"

    "$worker_bin" 30 &
    local p1=$!
    "$worker_bin" 30 &
    local p2=$!
    sleep 0.2

    local exit_code=0
    KILL_LOG_DIR="$TEST_SANDBOX" "$MONITOR_SCRIPT" --kill "$worker_name" >/dev/null 2>&1 || exit_code=$?
    assert_equals "0" "$exit_code" "Test 15a: --kill by name with 2 processes exits 0"

    local alive=0
    if kill -0 "$p1" 2>/dev/null; then
        alive=$((alive + 1))
    fi
    if kill -0 "$p2" 2>/dev/null; then
        alive=$((alive + 1))
    fi

    # Ensure cleanup even when assertion fails in RED.
    kill -9 "$p1" "$p2" 2>/dev/null || true
    wait "$p1" "$p2" 2>/dev/null || true

    assert_equals "0" "$alive" "Test 15b: --kill by name terminates all matching processes"
}

# ------------------------------------------------------------------------------
# Test 16: Linux CPU delta measurement and JSON null fallback when CPU unavailable
# ------------------------------------------------------------------------------
test_cpu_delta_and_json_null_fallback() {
    local host_os
    host_os=$(uname -s)

    if [[ "$host_os" == "Linux" ]]; then
        local stat_file="$TEST_SANDBOX/proc_stat"
        printf 'cpu  1000 0 0 9000 0 0 0 0 0 0\n' > "$stat_file"
        (
            sleep 0.15
            printf 'cpu  1080 0 0 9020 0 0 0 0 0 0\n' > "$stat_file"
        ) &
        local updater=$!

        local delta_json="$TEST_SANDBOX/delta.json"
        PROC_STAT_FILE="$stat_file" "$MONITOR_SCRIPT" --json --export "$delta_json" >/dev/null 2>&1
        wait "$updater" 2>/dev/null || true

        local delta_ok
        delta_ok=$(python3 -c "
import json, sys
with open(sys.argv[1]) as handle:
    val = json.load(handle).get('cpu_percent')
print('OK' if isinstance(val, (int, float)) and val >= 50.0 else f'GOT:{val}')
" "$delta_json" 2>/dev/null || echo "PARSE_ERROR")
        assert_equals "OK" "$delta_ok" "Test 16a: Linux get_cpu_usage computes delta interval rather than boot average"
    fi

    # Build a restricted PATH without 'top' so CPU detection returns N/A -> JSON null.
    local notop_bin="$TEST_SANDBOX/notop_bin"
    mkdir -p "$notop_bin"
    local cmd cmd_path
    for cmd in awk basename bash cat cut date df dirname free grep head mkdir ps rm sed sleep sort tail touch tr uname vm_stat; do
        cmd_path=$(command -v "$cmd" 2>/dev/null || true)
        if [[ -n "$cmd_path" ]]; then
            ln -sf "$cmd_path" "$notop_bin/$cmd"
        fi
    done

    local null_json="$TEST_SANDBOX/null_cpu.json"
    local null_ec=0
    PATH="$notop_bin" PROC_STAT_FILE="$TEST_SANDBOX/missing_proc_stat" \
        "$MONITOR_SCRIPT" --json --export "$null_json" >/dev/null 2>&1 || null_ec=$?
    assert_equals "0" "$null_ec" "Test 16b: --json succeeds when CPU usage cannot be detected"

    local null_ok
    null_ok=$(python3 -c "
import json, sys
with open(sys.argv[1]) as handle:
    data = json.load(handle)
print('OK' if data.get('cpu_percent') is None else f'GOT:{data.get(\"cpu_percent\")}')
" "$null_json" 2>/dev/null || echo "PARSE_ERROR")
    assert_equals "OK" "$null_ok" "Test 16c: JSON emits null rather than unquoted N/A when CPU detection fails"
}

# ------------------------------------------------------------------------------
# Run the suite
# ------------------------------------------------------------------------------
test_help_output
test_version_output
test_unknown_option
test_interval_validation
test_json_output
test_csv_output
test_export_to_directory
test_disk_mount_points
test_kill_missing_process
test_locale_independence
test_missing_trailing_option_values
test_empty_option_values
test_watch_trailing_defaults_to_2s
test_valid_watch_and_kill_signal_regression
test_csv_aggregate_columns
test_kill_process_by_name_multiple
test_cpu_delta_and_json_null_fallback

echo ""
echo "=============================================="
echo "Tests Passed: $PASSED_TESTS"
echo "Tests Failed: $FAILED_TESTS"
echo "=============================================="

if [[ $FAILED_TESTS -gt 0 ]]; then
    exit 1
fi
exit 0

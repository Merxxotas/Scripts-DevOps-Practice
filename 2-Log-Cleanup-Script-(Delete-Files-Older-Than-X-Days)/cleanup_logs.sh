#!/bin/bash
# ==============================================================================
# Script Name: cleanup_logs.sh
# Description: Enterprise-grade log cleanup utility with retention policy,
#              safety guardrails, size filtering, dry-run simulation, and audit logging.
# ==============================================================================

set -euo pipefail

# ANSI color codes
readonly COLOR_RED='\033[0;31m'
readonly COLOR_GREEN='\033[0;32m'
readonly COLOR_YELLOW='\033[1;33m'
readonly COLOR_BLUE='\033[0;34m'
readonly COLOR_CYAN='\033[0;36m'
readonly COLOR_BOLD='\033[1m'
readonly COLOR_RESET='\033[0m'

# Default configuration
LOG_DIR=""
RETENTION_DAYS=30
FILE_PATTERN="*.log"
MIN_SIZE_MB=0
RECURSIVE=false
DRY_RUN=false
LOG_FILE=""
VERBOSE=false
OUTPUT_MODE="human"
JSON_OUTPUT=false
CSV_OUTPUT=false
AUDIT_WRITE_WARNED=false

# Metrics counters
DELETED_PATHS=()
DELETED_SIZES=()
TOTAL_SCANNED=0
ELIGIBLE_COUNT=0
DELETED_COUNT=0
FAILED_COUNT=0
UNINSPECTABLE_COUNT=0
TOTAL_RECLAIMED_BYTES=0

# Prints usage and help message
show_help() {
    cat <<EOF
Log Cleanup Utility (Bash)
Usage: $0 -d <directory> [OPTIONS]

Required Arguments:
  -d <path>         Target directory containing log files to clean.

Optional Arguments:
  -t <days>         Retention threshold in days (default: 30).
  -p <pattern>      Filename glob matching pattern (default: "*.log").
  -m <mb>           Minimum file size threshold in Megabytes (default: 0).
  -r                Recursively scan child directories (default: flat scan).
  -n                Dry-run simulation mode (preview without deleting).
  -l <file>         Path to append persistent ISO-8601 audit logs.
      --json            Output result as JSON.
      --csv             Output result as CSV.
  -v                Enable verbose per-file diagnostic output.
  -h                Show this help and usage documentation.

Examples:
  $0 -d /var/log/myapp -t 14 -n
  $0 -d /var/log/myapp -t 30 -p "*.log" -r -l /var/log/cleanup_audit.log
EOF
}

err() { printf "%b\n" "${COLOR_RED}$*${COLOR_RESET}" >&2; }

# Writes messages to console and optional logfile with ISO-8601 timestamp
log_message() {
    local level="${1:-INFO}"
    local message="${2:-}"
    local timestamp
    timestamp="$(date -u +"%Y-%m-%dT%H:%M:%SZ" 2>/dev/null || date +"%Y-%m-%dT%H:%M:%SZ")"

    if [[ -n "$LOG_FILE" ]]; then
        if ! { printf "%s [%s] %s\n" "$timestamp" "$level" "$message" >> "$LOG_FILE"; } 2>/dev/null
        then
            if [[ "$AUDIT_WRITE_WARNED" != true ]]; then
                AUDIT_WRITE_WARNED=true
                printf "Warning: Failed to write audit log '%s'.\n" "$LOG_FILE" >&2
            fi
        fi
    fi
}

# Escapes a string for JSON string literals (RFC 8259)
json_escape() {
    local s="$1"
    s="${s//\\/\\\\}"
    s="${s//\"/\\\"}"
    s="${s//$'\b'/\\b}"
    s="${s//$'\f'/\\f}"
    s="${s//$'\n'/\\n}"
    s="${s//$'\r'/\\r}"
    s="${s//$'\t'/\\t}"
    if [[ "$s" =~ [[:cntrl:]] ]]; then
        local out="" i ch code
        for ((i = 0; i < ${#s}; i++)); do
            ch="${s:i:1}"
            if [[ "$ch" == [[:cntrl:]] ]]; then
                printf -v code '%04x' "'$ch"
                out="${out}\\u${code}"
            else
                out="${out}${ch}"
            fi
        done
        s="$out"
    fi
    printf '%s' "$s"
}

# Escapes and quotes a value as a CSV field (RFC 4180)
csv_escape() {
    local s="$1"
    s="${s//\"/\"\"}"
    printf '"%s"' "$s"
}

# Formats byte integers into human-readable strings
format_bytes() {
    local bytes="${1:-0}"
    if [[ "$bytes" -lt 1024 ]]; then
        printf "%d B" "$bytes"
    elif [[ "$bytes" -lt 1048576 ]]; then
        awk -v b="$bytes" 'BEGIN { printf "%.2f KB", b / 1024 }'
    elif [[ "$bytes" -lt 1073741824 ]]; then
        awk -v b="$bytes" 'BEGIN { printf "%.2f MB", b / 1048576 }'
    else
        awk -v b="$bytes" 'BEGIN { printf "%.2f GB", b / 1073741824 }'
    fi
}

# Queries file modification time in epoch seconds (cross-platform Linux/macOS).
# Returns 1 when every source fails — callers must fail closed (skip, never delete).
get_file_mtime() {
    local file="$1"
    local mtime
    if mtime="$(stat -c %Y "$file" 2>/dev/null)"; then printf '%s\n' "$mtime"; return 0; fi
    if mtime="$(stat -f %m "$file" 2>/dev/null)"; then printf '%s\n' "$mtime"; return 0; fi
    if mtime="$(date -r "$file" +%s 2>/dev/null)"; then printf '%s\n' "$mtime"; return 0; fi
    return 1
}

# Queries file size in bytes (cross-platform Linux/macOS).
# Returns 1 when every source fails — callers must fail closed (skip, never delete).
get_file_size() {
    local file="$1"
    local size
    if size="$(stat -c %s "$file" 2>/dev/null)"; then printf '%s\n' "$size"; return 0; fi
    if size="$(stat -f %z "$file" 2>/dev/null)"; then printf '%s\n' "$size"; return 0; fi
    if size="$(wc -c < "$file" 2>/dev/null)"; then printf '%s\n' "$size"; return 0; fi
    return 1
}

# Resolves canonical real path
get_realpath() {
    local path="$1"
    if command -v realpath >/dev/null 2>&1; then
        realpath "$path" 2>/dev/null || echo "$path"
    elif command -v readlink >/dev/null 2>&1; then
        readlink -f "$path" 2>/dev/null || echo "$path"
    else
        echo "$path"
    fi
}

# Validates path against critical system directory blacklist.
# Two classes of protection, both matched against the given path AND its
# resolved real path:
#   1. Full-tree roots (this root and everything under it) — system-owned
#      trees where log cleanup is never legitimate.
#   2. Exact-match roots — these roots themselves are protected, but their
#      children are the tool's legitimate targets (e.g. /var/log/myapp).
validate_safety_guardrails() {
    local target="$1"
    local resolved
    resolved="$(get_realpath "$target")"

    # Normalize paths by removing trailing slash if not root
    local norm_target="$target"
    if [[ "$norm_target" != "/" ]]; then
        norm_target="${norm_target%/}"
    fi

    local norm_resolved="$resolved"
    if [[ "$norm_resolved" != "/" ]]; then
        norm_resolved="${norm_resolved%/}"
    fi

    # System-owned trees: refuse the root itself and every subtree below it.
    # "/" is exact-only; every other entry blocks root + children.
    local -a full_tree_roots=(
        "/bin"
        "/sbin"
        "/usr"
        "/usr/bin"
        "/usr/sbin"
        "/etc"
        "/dev"
        "/proc"
        "/sys"
        "/boot"
        "/root"
        "/private/etc"
    )

    # Roots whose children are legitimate log directories.
    local -a exact_only_roots=(
        "/"
        "/var"
        "/var/run"
        "/var/log"
        "/tmp"
        "/home"
        "/private"
        "/private/var"
        "/private/tmp"
        "/Library"
        "/System"
        "/Applications"
        "/Volumes"
    )

    local home_real=""
    if [[ -n "${HOME:-}" ]]; then
        home_real="$(get_realpath "$HOME")"
        exact_only_roots+=("${HOME%/}" "${home_real%/}")
    fi

    local path
    for path in "$norm_target" "$norm_resolved"; do
        [[ -n "$path" ]] || continue
        for root in "${full_tree_roots[@]}"; do
            if [[ "$path" == "$root" || "$path" == "$root"/* ]]; then
                printf "%bError: Safety violation! Target directory '%s' is inside the protected system tree '%s'.%b\n" "$COLOR_RED" "$target" "$root" "$COLOR_RESET" >&2
                log_message "ERROR" "Execution blocked: Target directory '$target' is inside the protected system tree '$root'."
                return 1
            fi
        done
        for root in "${exact_only_roots[@]}"; do
            if [[ "$path" == "$root" ]]; then
                printf "%bError: Safety violation! Target directory '%s' is a protected system root.%b\n" "$COLOR_RED" "$target" "$COLOR_RESET" >&2
                log_message "ERROR" "Execution blocked: Target directory '$target' is a protected system root."
                return 1
            fi
        done
    done
    return 0
}

# Parses and validates command line arguments
parse_arguments() {
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -d)
                [[ $# -ge 2 ]] || { err "Option -d requires a value."; exit 1; }
                LOG_DIR="$2"; shift 2 ;;
            -t)
                [[ $# -ge 2 ]] || { err "Option -t requires a value."; exit 1; }
                if ! [[ "$2" =~ ^[0-9]+$ ]] || (( 10#$2 < 1 )); then
                    err "Retention days must be a positive integer (1 or more)."
                    exit 1
                fi
                RETENTION_DAYS="$2"; shift 2 ;;
            -p)
                [[ $# -ge 2 ]] || { err "Option -p requires a value."; exit 1; }
                FILE_PATTERN="$2"; shift 2 ;;
            -m)
                [[ $# -ge 2 ]] || { err "Option -m requires a value."; exit 1; }
                if ! [[ "$2" =~ ^[0-9]+(\.[0-9]+)?$ ]]; then
                    err "Minimum size must be a numeric value (e.g. 0, 1.5, 250)."
                    exit 1
                fi
                MIN_SIZE_MB="$2"; shift 2 ;;
            -r) RECURSIVE=true; shift ;;
            -n) DRY_RUN=true; shift ;;
            -l)
                [[ $# -ge 2 ]] || { err "Option -l requires a value."; exit 1; }
                LOG_FILE="$2"; shift 2 ;;
            -v) VERBOSE=true; shift ;;
            -h) show_help; exit 0 ;;
            --json) JSON_OUTPUT=true; shift ;;
            --csv) CSV_OUTPUT=true; shift ;;
            --)
                shift; break ;;
            -*)
                err "Unknown option: $1"; show_help; exit 1 ;;
            *)
                err "Unexpected argument: $1"; exit 1 ;;
        esac
    done

    if $JSON_OUTPUT && $CSV_OUTPUT; then
        err "Cannot use --json and --csv together"
        exit 1
    fi
    if $JSON_OUTPUT; then
        OUTPUT_MODE="json"
    elif $CSV_OUTPUT; then
        OUTPUT_MODE="csv"
    else
        OUTPUT_MODE="human"
    fi

    if [[ -z "$LOG_DIR" ]]; then
        err "Target directory (-d) is required."
        show_help
        exit 1
    fi
}

# Do not stage in an operator-controlled TMPDIR or mutate the scan tree.
scan_scratch_root() {
    local target="$1" candidate physical owner
    for candidate in /tmp /var/tmp; do
        physical="$(cd -P -- "$candidate" && pwd -P)" || continue
        [[ "$physical" != "$target" && "$physical" != "$target/"* ]] || continue
        [[ -k "$physical" ]] || continue
        owner="$(stat -c %u "$physical" 2>/dev/null || stat -f %u "$physical")" || continue
        [[ "$owner" == 0 ]] || continue
        printf '%s\n' "$physical"
        return 0
    done
    return 1
}

# Open independent read/write offsets before unlinking; the listing has no path during the scan.
open_scan_spool() {
    local root="$1" scratch spool rc=0
    scratch="$(mktemp -d "$root/log-cleanup.XXXXXXXX")" || return 1
    spool="$scratch/paths"
    { exec 9>"$spool" && exec 8<"$spool"; } || rc=1
    rm -f "$spool" || rc=1
    rmdir "$scratch" || rc=1
    return "$rc"
}

stage_scan() {
    local target="$1" root
    root="$(scan_scratch_root "$target")" || return 1
    open_scan_spool "$root" || return 1

    local -a find_cmd=(find "$LOG_DIR")
    if [[ "$RECURSIVE" = false ]]; then
        find_cmd+=(-maxdepth 1)
    fi
    find_cmd+=(-type f -name "$FILE_PATTERN" -print0)

    # pipefail covers both the enumerator and the process writing the complete listing.
    local rc=0
    "${find_cmd[@]}" 8<&- 9>&- | cat 8<&- >&9 9>&- || rc=1
    exec 9>&-
    return "$rc"
}

# Main execution entrypoint
main() {
    parse_arguments "$@"

    if [[ ! -d "$LOG_DIR" ]]; then
        printf "%bError: Target directory '%s' does not exist.%b\n" "$COLOR_RED" "$LOG_DIR" "$COLOR_RESET" >&2
        log_message "ERROR" "Target directory does not exist: $LOG_DIR"
        exit 1
    fi

    if ! validate_safety_guardrails "$LOG_DIR"; then
        exit 1
    fi

    local resolved_dir
    resolved_dir="$(get_realpath "$LOG_DIR")"

    # Pre-flight writability check (spec section 5.2): a deletion run is refused
    # outright when the target directory is not writable, rather than failing
    # file-by-file midway through the batch.
    if [[ "$DRY_RUN" != true ]]; then
        local probe="${resolved_dir%/}/.cleanup_probe_$$"
        if ! ( : > "$probe" ) 2>/dev/null; then
            printf "%bError: Target directory '%s' is not writable by the current user.%b\n" "$COLOR_RED" "$LOG_DIR" "$COLOR_RESET" >&2
            log_message "ERROR" "Target directory is not writable: $LOG_DIR"
            exit 1
        fi
        rm -f "$probe" 2>/dev/null || true
    fi
    # Setup audit log header
    if [[ -n "$LOG_FILE" ]]; then
        local log_dir_parent
        log_dir_parent="$(dirname "$LOG_FILE")"
        if [[ ! -d "$log_dir_parent" ]] && ! mkdir -p "$log_dir_parent" 2>/dev/null; then
            if [[ "$AUDIT_WRITE_WARNED" != true ]]; then
                AUDIT_WRITE_WARNED=true
                printf "Warning: Failed to write audit log '%s' (mkdir failed).\n" \
                    "$LOG_FILE" >&2
            fi
        fi
    fi

    log_message "INFO" "Log cleanup initiated for '$resolved_dir' (Retention: ${RETENTION_DAYS}d, Pattern: '$FILE_PATTERN', Recursive: $RECURSIVE, DryRun: $DRY_RUN, MinSizeMB: $MIN_SIZE_MB)"

    # Anchor retention to the scan start; a slow listing must not age files into eligibility.
    local current_epoch cutoff_seconds cutoff_epoch
    current_epoch="$(date +%s)"
    cutoff_seconds=$(( RETENTION_DAYS * 86400 ))
    cutoff_epoch=$(( current_epoch - cutoff_seconds ))

    local scan_target
    if ! scan_target="$(CDPATH='' cd -P -- "$LOG_DIR" && pwd -P)" 2>/dev/null ||
       ! stage_scan "$scan_target" 2>/dev/null; then
        local diagnostic='Error: File enumeration failed; no log files were processed.'
        printf '%s\n' "$diagnostic" >&2
        log_message "ERROR" "$diagnostic"
        exit 2
    fi

    local mode_label
    if [[ "$DRY_RUN" = true ]]; then
        mode_label="$(printf "%bDRY RUN (Simulation)%b" "$COLOR_YELLOW" "$COLOR_RESET")"
    else
        mode_label="$(printf "%bLIVE (Deletions Active)%b" "$COLOR_GREEN" "$COLOR_RESET")"
    fi

    if [[ "$OUTPUT_MODE" == "human" ]]; then
        printf "%b============================================================%b\n" "$COLOR_BLUE" "$COLOR_RESET"
        printf "%b                DevOps Log Cleanup Utility                  %b\n" "$COLOR_BLUE" "$COLOR_RESET"
        printf "%b============================================================%b\n" "$COLOR_BLUE" "$COLOR_RESET"
        printf "Target Directory : %b%s%b\n" "$COLOR_CYAN" "$resolved_dir" "$COLOR_RESET"
        printf "Retention Policy : %bOlder than %s days%b\n" "$COLOR_YELLOW" "$RETENTION_DAYS" "$COLOR_RESET"
        printf "Matching Pattern : %b%s%b\n" "$COLOR_CYAN" "$FILE_PATTERN" "$COLOR_RESET"
        printf "Min Size Filter  : %b%s MB%b\n" "$COLOR_CYAN" "$MIN_SIZE_MB" "$COLOR_RESET"
        printf "Recursive Scan   : %b%s%b\n" "$COLOR_CYAN" "$RECURSIVE" "$COLOR_RESET"
        printf "Execution Mode   : %b\n" "$mode_label"
        if [[ -n "$LOG_FILE" ]]; then
            printf "Audit Log File   : %b%s%b\n" "$COLOR_CYAN" "$LOG_FILE" "$COLOR_RESET"
        fi
        printf "\n%bScanning target files...%b\n" "$COLOR_BLUE" "$COLOR_RESET"
    fi

    local min_size_bytes
    min_size_bytes=$(awk -v m="$MIN_SIZE_MB" 'BEGIN { printf "%.0f", m * 1048576 }')

    # Read from the retained descriptor in this process; signals stop further deletions.
    local file_path
    while IFS= read -r -d '' file_path <&8; do
        ((TOTAL_SCANNED++)) || true

        local file_mtime
        if ! file_mtime="$(get_file_mtime "$file_path")"; then
            if [[ "$OUTPUT_MODE" == "human" ]]; then
                printf "%b✗ Uninspectable:%b %s (could not determine modification time)\n" "$COLOR_RED" "$COLOR_RESET" "$file_path" >&2
            fi
            log_message "ERROR" "UNINSPECTABLE (mtime): $file_path — file skipped, no action taken."
            ((UNINSPECTABLE_COUNT++)) || true
            continue
        fi
        local file_size
        if ! file_size="$(get_file_size "$file_path")"; then
            if [[ "$OUTPUT_MODE" == "human" ]]; then
                printf "%b✗ Uninspectable:%b %s (could not determine file size)\n" "$COLOR_RED" "$COLOR_RESET" "$file_path" >&2
            fi
            log_message "ERROR" "UNINSPECTABLE (size): $file_path — file skipped, no action taken."
            ((UNINSPECTABLE_COUNT++)) || true
            continue
        fi

        # Check age threshold
        if [[ "$file_mtime" -le "$cutoff_epoch" ]]; then
            # Check minimum size threshold
            if [[ "$file_size" -ge "$min_size_bytes" ]]; then
                ((ELIGIBLE_COUNT++)) || true
                TOTAL_RECLAIMED_BYTES=$(( TOTAL_RECLAIMED_BYTES + file_size ))

                local formatted_size
                formatted_size="$(format_bytes "$file_size")"
                local age_days
                age_days=$(( (current_epoch - file_mtime) / 86400 ))

                if [[ "$DRY_RUN" = true ]]; then
                    if [[ "$OUTPUT_MODE" == "human" ]]; then
                        printf "%b[DRY RUN]%b Would delete: %s (%s, %d days old)\n" "$COLOR_YELLOW" "$COLOR_RESET" "$file_path" "$formatted_size" "$age_days"
                    fi
                    log_message "INFO" "[DRY RUN] Would delete: $file_path (Size: $formatted_size, Age: ${age_days}d)"
                    DELETED_PATHS+=("$file_path")
                    DELETED_SIZES+=("$file_size")
                    ((DELETED_COUNT++)) || true
                else
                    if rm -f "$file_path" 2>/dev/null; then
                        if [[ "$OUTPUT_MODE" == "human" ]]; then
                            printf "%b✓ Deleted:%b %s (%s, %d days old)\n" "$COLOR_GREEN" "$COLOR_RESET" "$file_path" "$formatted_size" "$age_days"
                        fi
                        log_message "INFO" "DELETED: $file_path (Size: $formatted_size, Age: ${age_days}d)"
                        DELETED_PATHS+=("$file_path")
                        DELETED_SIZES+=("$file_size")
                        ((DELETED_COUNT++)) || true
                    else
                        if [[ "$OUTPUT_MODE" == "human" ]]; then
                            printf "%b✗ Failed to delete:%b %s\n" "$COLOR_RED" "$COLOR_RESET" "$file_path" >&2
                        fi
                        log_message "ERROR" "FAILED to delete: $file_path"
                        ((FAILED_COUNT++)) || true
                    fi
                fi
            elif [[ "$VERBOSE" = true && "$OUTPUT_MODE" == "human" ]]; then
                printf "%b[SKIP - SIZE]%b %s is below minimum size threshold (%s < %s MB)\n" "$COLOR_CYAN" "$COLOR_RESET" "$file_path" "$(format_bytes "$file_size")" "$MIN_SIZE_MB"
            fi
        elif [[ "$VERBOSE" = true && "$OUTPUT_MODE" == "human" ]]; then
            local file_age
            file_age=$(( (current_epoch - file_mtime) / 86400 ))
            printf "%b[SKIP - AGE]%b %s is within retention period (%d days <= %d days)\n" "$COLOR_CYAN" "$COLOR_RESET" "$file_path" "$file_age" "$RETENTION_DAYS"
        fi
    done
    exec 8<&-

    local total_space_formatted
    total_space_formatted="$(format_bytes "$TOTAL_RECLAIMED_BYTES")"

    if [[ "$OUTPUT_MODE" == "human" ]]; then
        printf "\n%b============================================================%b\n" "$COLOR_BLUE" "$COLOR_RESET"
        printf "%b                    Execution Summary                       %b\n" "$COLOR_BLUE" "$COLOR_RESET"
        printf "%b============================================================%b\n" "$COLOR_BLUE" "$COLOR_RESET"
        printf "Total Files Scanned : %b%d%b\n" "$COLOR_BOLD" "$TOTAL_SCANNED" "$COLOR_RESET"
        printf "Eligible for Purge  : %b%d%b\n" "$COLOR_BOLD" "$ELIGIBLE_COUNT" "$COLOR_RESET"
        printf "Files Processed     : %b%d%b\n" "$COLOR_GREEN" "$DELETED_COUNT" "$COLOR_RESET"
        printf "Failed Deletions    : %b%d%b\n" "$COLOR_RED" "$FAILED_COUNT" "$COLOR_RESET"
        printf "Uninspectable Files : %b%d%b\n" "$COLOR_RED" "$UNINSPECTABLE_COUNT" "$COLOR_RESET"
        printf "Storage Reclaimed   : %b%b%s%b\n" "$COLOR_BOLD" "$COLOR_GREEN" "$total_space_formatted" "$COLOR_RESET"
        printf "%b============================================================%b\n" "$COLOR_BLUE" "$COLOR_RESET"
    fi

    if [[ "$OUTPUT_MODE" == "json" ]]; then
        local files_json="" escaped_path=""
        local i
        for ((i=0; i<${#DELETED_PATHS[@]}; i++)); do
            if [[ -n "$files_json" ]]; then files_json="${files_json}, "; fi
            escaped_path="$(json_escape "${DELETED_PATHS[$i]}")"
            files_json="${files_json}{\"path\": \"${escaped_path}\""
            files_json="${files_json}, \"size_bytes\": ${DELETED_SIZES[$i]}}"
        done
        local outcome
        if [[ "$DRY_RUN" == true ]]; then outcome="dry-run"; elif [[ "$FAILED_COUNT" -gt 0 || "$UNINSPECTABLE_COUNT" -gt 0 ]]; then outcome="failed"; else outcome="success"; fi
        printf '{\n  "scanned": %s,\n  "eligible": %s,\n  "deleted": %s,\n  "failed": %s,\n  "uninspectable": %s,\n  "reclaimed_bytes": %s,\n  "outcome": "%s",\n  "files": [%s]\n}\n' "$TOTAL_SCANNED" "$ELIGIBLE_COUNT" "$DELETED_COUNT" "$FAILED_COUNT" "$UNINSPECTABLE_COUNT" "$TOTAL_RECLAIMED_BYTES" "$outcome" "$files_json"
    elif [[ "$OUTPUT_MODE" == "csv" ]]; then
        printf 'path,size_bytes\n'
        local i
        for ((i=0; i<${#DELETED_PATHS[@]}; i++)); do
            printf '%s,%s\n' "$(csv_escape "${DELETED_PATHS[$i]}")" "${DELETED_SIZES[$i]}"
        done
    fi

    log_message "INFO" "Cleanup completed: Scanned=$TOTAL_SCANNED, Eligible=$ELIGIBLE_COUNT, Processed=$DELETED_COUNT, Failed=$FAILED_COUNT, Uninspectable=$UNINSPECTABLE_COUNT, Reclaimed=$total_space_formatted"

    if [[ "$FAILED_COUNT" -gt 0 || "$UNINSPECTABLE_COUNT" -gt 0 ]]; then
        exit 2
    fi

    exit 0
}

main "$@"

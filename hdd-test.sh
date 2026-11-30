#!/bin/bash

set -o pipefail

# ============================================================================
# HDD Destructive Testing Script (Simplified)
# ============================================================================

readonly SCRIPT_VERSION="2.1"
readonly SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_NAME="$(basename "$0")"
readonly WORK_DIR="/run/hdd-test"
readonly LOCK_FILE="/run/hdd-test.lock"
readonly SESSION_NAME="hdd-test"
readonly TERMINATION_FILE="$WORK_DIR/termination.txt"

# Configuration
ARCHIVE_OUTPUT=""
ACTION="test"
DRIVES=()
START_TIME=""
SESSION_START_TIMESTAMP=""

# ============================================================================
# UTILITY FUNCTIONS
# ============================================================================

log() {
    local level="$1"
    shift
    local msg="$*"
    local timestamp=$(date '+%Y-%m-%d %H:%M:%S')
    echo "[$timestamp] [$level] $msg"
}

log_info() { log "INFO" "$@"; }
log_warn() { log "WARN" "$@"; }
log_error() { log "ERROR" "$@"; }
log_debug() { [[ -n "$DEBUG" ]] && log "DEBUG" "$@"; }

is_terminated() {
    [[ -f "$TERMINATION_FILE" ]]
}

die() {
    log_error "$@"
    exit 1
}

usage() {
    cat << 'HELP'
HDD Destructive Testing Script (Badblocks Only)

USAGE:
  sudo ./hdd-test.sh [OPTIONS] DRIVE [DRIVE...]
  sudo ./hdd-test.sh --status
  sudo ./hdd-test.sh --attach
  sudo ./hdd-test.sh --help

OPTIONS:
  --output PATH          Specify archive destination (default: ~/hdd-test-*.tar.gz)
  --status               Display current test status
  --attach               Attach to running tmux session
  --help                 Display this help message

EXAMPLES:
  sudo ./hdd-test.sh sda
  sudo ./hdd-test.sh sda sdb
  sudo ./hdd-test.sh --output /mnt/backup sda sdb
  sudo ./hdd-test.sh --status
  sudo ./hdd-test.sh --attach

NOTES:
  - Tests run badblocks in destructive 4-pattern mode
  - Output is shown in tmux terminal in real-time
  - You can safely detach from SSH while testing continues
  - Results are archived in a tar.gz file with timestamp
  
HELP
}

check_root() {
    if [[ $EUID -ne 0 ]]; then
        die "This script must be run as root (use sudo)"
    fi
}

check_dependencies() {
    local deps=(badblocks tmux tar lsblk findmnt flock)
    local missing=()
    
    for cmd in "${deps[@]}"; do
        if ! command -v "$cmd" &>/dev/null; then
            missing+=("$cmd")
        fi
    done
    
    if [[ ${#missing[@]} -gt 0 ]]; then
        die "Missing required dependencies: ${missing[*]}"
    fi
}

check_tmpfs() {
    local path="${1:-$WORK_DIR}" fs_type
    fs_type=$(findmnt -n -o FSTYPE -T "$path" 2>/dev/null) ||
        die "Cannot determine filesystem type for $path"
    [[ "$fs_type" == tmpfs || "$fs_type" == ramfs ]] ||
        die "$path must be on tmpfs or ramfs (found $fs_type)"
    
    local available_space
    available_space=$(df -Pk "$path" | awk 'NR==2 {print $4}')
    [[ "$available_space" =~ ^[0-9]+$ ]] || die "Cannot determine available space in $path"
    if [[ $available_space -lt 10240 ]]; then
        die "/run has insufficient available space (need at least 10MB)"
    fi
    
    log_info "Verified /run is available with sufficient space"
}

get_original_user() {
    if [[ -n "$SUDO_USER" ]]; then
        echo "$SUDO_USER"
    else
        whoami
    fi
}

get_home_dir() {
    local home
    if [[ -n "${SUDO_USER:-}" ]]; then
        home=$(getent passwd "$SUDO_USER" | cut -d: -f6) ||
            die "Cannot find home directory for $SUDO_USER"
    else
        home="${HOME:-}"
    fi
    [[ -n "$home" && -d "$home" ]] || die "Home directory does not exist: $home"
    printf '%s\n' "$home"
}

resolve_archive_output() {
    local directory name
    [[ -n "$ARCHIVE_OUTPUT" ]] || ARCHIVE_OUTPUT=$(get_home_dir) || return 1
    if [[ -d "$ARCHIVE_OUTPUT" ]]; then
        directory=$ARCHIVE_OUTPUT
        name=""
    else
        directory=$(dirname "$ARCHIVE_OUTPUT")
        name=$(basename "$ARCHIVE_OUTPUT")
    fi
    directory=$(cd "$directory" && pwd -P) || die "Archive directory does not exist: $directory"
    [[ -w "$directory" ]] || die "Archive directory is not writable: $directory"
    ARCHIVE_OUTPUT="$directory${name:+/$name}"
}

# ============================================================================
# DRIVE VALIDATION FUNCTIONS
# ============================================================================

validate_drive_exists() {
    local drive="$1"
    local devpath="/dev/$drive"
    
    if [[ ! -b "$devpath" ]]; then
        return 1
    fi
    return 0
}

get_drive_model() {
    local drive="$1"
    lsblk -n -o MODEL "/dev/$drive" 2>/dev/null | head -1 || echo "Unknown"
}

get_drive_capacity() {
    local drive="$1"
    lsblk -b -n -d -o SIZE "/dev/$drive" 2>/dev/null | tr -d ' ' || echo "0"
}

is_drive_mounted() {
    local drive="$1"
    if findmnt -n "/dev/$drive" &>/dev/null; then
        return 0  # mounted
    fi
    
    # Check partitions
    for part in /dev/${drive}*; do
        if [[ -b "$part" ]] && findmnt -n "$part" &>/dev/null; then
            return 0
        fi
    done
    
    return 1  # not mounted
}

is_system_disk() {
    local drive="$1"
    local root_disk=$(lsblk -n -d -o NAME $(findmnt -n -o SOURCE /) 2>/dev/null | head -1)
    local root_disk_base=$(echo "$root_disk" | sed 's/[0-9]*$//')
    
    if [[ "$drive" == "$root_disk_base" ]] || [[ "$drive" == "$root_disk" ]]; then
        return 0
    fi
    return 1
}

is_in_raid_lvm_zfs() {
    local drive="$1"
    
    # Check RAID
    if [[ -d /sys/block/$drive/holders ]] && [[ -n "$(ls -A /sys/block/$drive/holders 2>/dev/null)" ]]; then
        return 0
    fi
    
    # Check LVM
    if pvdisplay "/dev/$drive" &>/dev/null 2>&1; then
        return 0
    fi
    
    # Check ZFS (basic check)
    if command -v zpool &>/dev/null && zpool status 2>/dev/null | grep -q "/dev/$drive"; then
        return 0
    fi
    
    return 1
}

is_active_swap() {
    local drive="$1"
    swapon --show 2>/dev/null | grep -q "/dev/$drive"
}

validate_all_drives() {
    local all_valid=true
    local drive other device type
    local -a seen_drives=()
    local -a seen_devices=()
    
    for drive in "${DRIVES[@]}"; do
        for other in "${seen_drives[@]}"; do
            [[ "$drive" != "$other" ]] || die "Drive specified more than once: $drive"
        done
        seen_drives+=("$drive")
        [[ "$drive" =~ ^[a-zA-Z0-9._-]+$ ]] || die "Invalid drive name: $drive"
        if ! validate_drive_exists "$drive"; then
            log_error "Drive /dev/$drive does not exist"
            all_valid=false
            continue
        fi
        device=$(readlink -f "/dev/$drive") || die "Cannot resolve /dev/$drive"
        for other in "${seen_devices[@]}"; do
            [[ "$device" != "$other" ]] || die "Same device specified more than once: $drive"
        done
        seen_devices+=("$device")
        type=$(lsblk -d -n -o TYPE "/dev/$drive") || die "Cannot identify /dev/$drive"
        [[ "$type" == disk ]] || die "/dev/$drive is not a whole disk (type: $type)"
        
        if is_drive_mounted "$drive"; then
            log_error "Drive /dev/$drive is currently mounted"
            all_valid=false
            continue
        fi
        
        if is_system_disk "$drive"; then
            log_error "Drive /dev/$drive is the system disk"
            all_valid=false
            continue
        fi
        
        if is_in_raid_lvm_zfs "$drive"; then
            log_error "Drive /dev/$drive is part of RAID, LVM, or ZFS configuration"
            all_valid=false
            continue
        fi
        
        if is_active_swap "$drive"; then
            log_error "Drive /dev/$drive is active swap"
            all_valid=false
            continue
        fi
        
        local capacity=$(get_drive_capacity "$drive")
        log_info "Validated: /dev/$drive ($(get_drive_model "$drive")) - $((capacity / 1024 / 1024 / 1024)) GB"
    done
    
    if ! $all_valid; then
        die "Drive validation failed"
    fi
}

# ============================================================================
# SESSION MANAGEMENT
# ============================================================================

acquire_lock() {
    if ! mkdir -p "$(dirname "$LOCK_FILE")" 2>/dev/null; then
        return 1
    fi
    
    exec {lock_fd}>"$LOCK_FILE"
    if ! flock -n $lock_fd; then
        return 1
    fi
    echo $$ > "$LOCK_FILE"
    return 0
}

release_lock() {
    if [[ -n "$lock_fd" ]]; then
        flock -u $lock_fd 2>/dev/null
        exec {lock_fd}>&-
    fi
}

check_existing_session() {
    if tmux has-session -t "$SESSION_NAME" 2>/dev/null; then
        return 0  # session exists
    fi
    return 1  # no session
}

# ============================================================================
# INITIALIZATION
# ============================================================================

init_work_dir() {
    if ! mkdir -p "$WORK_DIR"; then
        die "Failed to create work directory $WORK_DIR"
    fi

    # Never carry a termination marker over from a previous session.
    rm -f "$TERMINATION_FILE"
    
    local timestamp=$(date '+%Y-%m-%d %H:%M:%S')
    echo "$timestamp" > "$WORK_DIR/start-time.txt" || die "Failed to write start time"
    date '+%s' > "$WORK_DIR/start-epoch.txt" || die "Failed to write start timestamp"
    
    cat > "$WORK_DIR/session.info" << INFO
Session Start: $timestamp
Drives: ${DRIVES[*]}
Archive Destination: ${ARCHIVE_OUTPUT:-$(get_home_dir)}
Version: $SCRIPT_VERSION
INFO
    [[ $? -eq 0 ]] || die "Failed to write session information"
}

# ============================================================================
# BADBLOCKS EXECUTION
# ============================================================================

run_badblocks() {
    local drive="$1"
    local output_file="$WORK_DIR/badblocks-$drive.txt"
    local start_time end_time start_epoch end_epoch
    local -a exit_codes
    
    start_time=$(date '+%Y-%m-%d %H:%M:%S')
    start_epoch=$(date '+%s')
    echo "[$drive] Testing /dev/$drive; Start Time: $start_time"
    # Ignore SIGINT in each pipeline stage. On Ctrl-C the trap handler
    # terminates badblocks with SIGTERM, which lets tee and awk flush the
    # partial output before the pipeline closes.
    (trap '' INT; badblocks -wsv -b 4096 -c 1024 "/dev/$drive") 2>&1 |
        (trap '' INT; tee "$output_file") |
        (trap '' INT; awk -v RS='\r' -v drive="$drive" '{
            count = split($0, lines, "\n")
            for (i = 1; i <= count; i++)
                if (lines[i] != "") printf "[%s] %s\n", drive, lines[i]
            fflush()
        }')
    exit_codes=("${PIPESTATUS[@]}")
    end_time=$(date '+%Y-%m-%d %H:%M:%S')
    end_epoch=$(date '+%s')
    echo "[$drive] End Time: $end_time; Badblocks Exit Code: ${exit_codes[0]}"
    echo "[$drive] Result: $(evaluate_drive_results "${exit_codes[0]}")"
    printf '[%s] Elapsed: %s seconds\n' "$drive" "$((end_epoch - start_epoch))"
    if (( exit_codes[1] != 0 || exit_codes[2] != 0 )); then
        log_error "[$drive] Failed to record or display output"
        return 1
    fi
    return "${exit_codes[0]}"
}

# ============================================================================
# RESULT PROCESSING
# ============================================================================

evaluate_drive_results() {
    local exit_code=$1

    if is_terminated; then
        echo "TERMINATED"
    elif [[ $exit_code -eq 0 ]]; then
        echo "PASS"
    else
        echo "FAIL"
    fi
}

# ============================================================================
# INTERRUPTION HANDLING
# ============================================================================

# Find descendant PIDs. pgrep is preferred; GNU ps is the fallback.
list_child_pids() {
    local parent="$1"

    if command -v pgrep &>/dev/null; then
        pgrep -P "$parent" 2>/dev/null
    else
        ps -o pid= --ppid "$parent" 2>/dev/null
    fi
}

is_badblocks_process() {
    local pid="$1" comm command word

    comm=$(ps -o comm= -p "$pid" 2>/dev/null)
    [[ "${comm##*/}" == badblocks ]] && return 0

    # Scripts (and test doubles) show up as their interpreter in comm, so also
    # check for an executable word whose basename is exactly "badblocks".
    command=$(ps -o command= -p "$pid" 2>/dev/null)
    for word in $command; do
        [[ "${word##*/}" == badblocks ]] && return 0
    done
    return 1
}

# Terminate only badblocks descendants, leaving the logging pipeline alive so
# the partial output can still be written to the session log.
terminate_badblocks_descendants() {
    local parent="$1" signal="$2" child

    for child in $(list_child_pids "$parent"); do
        [[ -n "$child" ]] || continue
        if is_badblocks_process "$child"; then
            kill -"$signal" "$child" 2>/dev/null || true
        fi
        terminate_badblocks_descendants "$child" "$signal"
    done
}

mark_terminated() {
    local signal="$1" timestamp
    timestamp=$(date '+%Y-%m-%d %H:%M:%S')

    # Claim the marker atomically; only the first signal handler writes the
    # termination report.
    if ! (set -o noclobber; printf 'Status: TERMINATED\nSignal: SIG%s\nTerminated: %s\n' \
        "$signal" "$timestamp" > "$TERMINATION_FILE") 2>/dev/null; then
        return 1
    fi

    # Append directly as well: the session log must contain the termination
    # marker even if the display pipeline is disrupted.
    {
        echo ""
        echo "================================================================================"
        echo "TEST TERMINATED"
        echo "Signal: SIG$signal"
        echo "Terminated: $timestamp"
        echo "Partial results will be archived."
        echo "================================================================================"
    } >> "$WORK_DIR/session.log"

    {
        echo ""
        echo "Status: TERMINATED"
        echo "Signal: SIG$signal"
        echo "Terminated: $timestamp"
    } >> "$WORK_DIR/session.info"
}

on_signal() {
    local signal="$1"

    if [[ -n "${TERMINATION_HANDLED:-}" ]]; then
        log_warn "Still waiting for badblocks to stop; forcing termination (SIG$signal)"
        terminate_badblocks_descendants "$BASHPID" KILL
        return 0
    fi
    TERMINATION_HANDLED=1

    if ! mark_terminated "$signal"; then
        # Another process in the pipeline already started the shutdown.
        return 0
    fi

    log_warn "Received SIG$signal - stopping badblocks; partial results will be archived"
    terminate_badblocks_descendants "$BASHPID" TERM
}

# ============================================================================
# ARCHIVE CREATION
# ============================================================================

create_archive() {
    # Use stored start time for archive filename consistency
    local timestamp=$(cat "$WORK_DIR/start-time.txt" 2>/dev/null | tr ':' '-' | tr ' ' '-')
    
    if [[ -z "$timestamp" ]]; then
        timestamp=$(date '+%Y-%m-%d-%H-%M-%S')
    fi
    
    local archive_name="hdd-test-$timestamp.tar.gz"
    local drive
    local -a archive_files=(session.info start-time.txt start-epoch.txt session.log)
    if is_terminated; then
        archive_files+=(termination.txt)
    fi
    for drive in "${DRIVES[@]}"; do
        archive_files+=("badblocks-$drive.txt")
    done
    
    # Create archive
    local ram_archive="$WORK_DIR/hdd-test-$timestamp.tar.gz"
    if ! tar -czf "$ram_archive" -C "$WORK_DIR" "${archive_files[@]}"; then
        log_error "Failed to create archive"
        return 1
    fi
    
    log_info "Archive created: $ram_archive"
    
    # Determine destination
    local final_dest
    if [[ -n "$ARCHIVE_OUTPUT" ]]; then
        # If output is a directory, append the filename
        if [[ -d "$ARCHIVE_OUTPUT" ]]; then
            final_dest="$ARCHIVE_OUTPUT/$archive_name"
        else
            final_dest="$ARCHIVE_OUTPUT"
        fi
    else
        local home_dir=$(get_home_dir)
        final_dest="$home_dir/$archive_name"
    fi
    
    # Validate destination directory exists
    local dest_dir=$(dirname "$final_dest")
    if [[ ! -d "$dest_dir" ]]; then
        log_error "Destination directory does not exist: $dest_dir"
        return 1
    fi
    
    # Prevent overwriting
    if [[ -f "$final_dest" ]]; then
        log_error "Archive already exists: $final_dest"
        return 1
    fi
    
    # Copy archive to destination
    if ! (set -o noclobber; cat "$ram_archive" > "$final_dest"); then
        log_error "Failed to copy archive to $final_dest"
        log_info "RAM archive preserved at: $ram_archive"
        return 1
    fi
    
    log_info "Archive copied to: $final_dest"
    
    return 0
}

# ============================================================================
# MAIN TESTING LOOP
# ============================================================================

run_tests() {
    local start_time end_time start_epoch end_epoch drive pid status=0
    local -a pids=()
    start_time=$(<"$WORK_DIR/start-time.txt")
    start_epoch=$(<"$WORK_DIR/start-epoch.txt")

    trap 'on_signal INT' INT
    trap 'on_signal TERM' TERM
    trap 'on_signal HUP' HUP
    
    log_info "Starting HDD testing for drives: ${DRIVES[*]}"
    log_info "Start Time: $start_time"
    echo ""
    
    for drive in "${DRIVES[@]}"; do
        if is_terminated; then
            log_warn "[$drive] Not started: test session terminated"
            continue
        fi
        run_badblocks "$drive" &
        pids+=("$!")
    done
    for pid in "${pids[@]}"; do
        wait "$pid" || status=1
    done
    
    end_time=$(date '+%Y-%m-%d %H:%M:%S')
    end_epoch=$(date '+%s')
    
    echo "================================================================================"
    if is_terminated; then
        echo "Testing Terminated (partial results)"
        echo "Start Time: $start_time"
        echo "End Time: $end_time"
        echo "Elapsed: $((end_epoch - start_epoch)) seconds"
        echo "Status: TERMINATED"
        echo "================================================================================"
        log_warn "Test terminated before completion; partial results will be archived"
        status=130
    else
        echo "Testing Complete"
        echo "Start Time: $start_time"
        echo "End Time: $end_time"
        echo "Elapsed: $((end_epoch - start_epoch)) seconds"
        echo "================================================================================"
        if (( status != 0 )); then
            log_error "One or more tests or output streams failed"
        else
            log_info "All tests completed"
        fi
    fi

    trap - INT TERM HUP
    return "$status"
}

# ============================================================================
# ARGUMENT PARSING AND MAIN
# ============================================================================

parse_arguments() {
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --output)
                [[ $# -ge 2 && -n "$2" ]] || die "--output requires a path"
                ARCHIVE_OUTPUT="$2"
                shift 2
                ;;
            --status)
                ACTION="status"
                shift
                ;;
            --attach)
                ACTION="attach"
                shift
                ;;
            --help)
                usage
                exit 0
                ;;
            -*)
                log_error "Unknown option: $1"
                usage
                exit 1
                ;;
            *)
                DRIVES+=("$1")
                shift
                ;;
        esac
    done
}

main() {
    parse_arguments "$@"
    if [[ "$ACTION" == test && ${#DRIVES[@]} -eq 0 ]]; then
        usage
        exit 1
    fi
    check_root
    check_dependencies
    check_tmpfs /run
    mkdir -p "$WORK_DIR" || die "Failed to create $WORK_DIR"
    check_tmpfs
    
    # Handle action commands
    case "$ACTION" in
        status)
            if tmux capture-pane -t "$SESSION_NAME" -p 2>/dev/null; then
                if [[ -f "$WORK_DIR/start-epoch.txt" ]]; then
                    local start_epoch now
                    start_epoch=$(<"$WORK_DIR/start-epoch.txt")
                    now=$(date '+%s')
                    printf 'Elapsed so far: %s seconds\n' "$((now - start_epoch))"
                fi
            else
                echo "No active test session"
            fi
            exit 0
            ;;
        attach)
            tmux attach-session -t "$SESSION_NAME" 2>/dev/null || echo "No active test session"
            exit 0
            ;;
        test)
            if [[ ${#DRIVES[@]} -eq 0 ]]; then
                usage
                exit 0
            fi
            ;;
    esac
    
    # Validate drives
    validate_all_drives
    resolve_archive_output
    
    # Check for existing session
    if check_existing_session; then
        die "Test session already running. Use: sudo ./$SCRIPT_NAME --attach"
    fi
    
    # Acquire lock
    if ! acquire_lock; then
        die "Another test session is in progress"
    fi
    if check_existing_session; then
        release_lock
        die "Test session already running. Use: sudo ./$SCRIPT_NAME --attach"
    fi
    
    # Confirm before destructive operation
    echo ""
    log_warn "DESTRUCTIVE TEST WARNING"
    log_warn "======================================="
    log_warn "This will ERASE all data on:"
    for drive in "${DRIVES[@]}"; do
        log_warn "  /dev/$drive"
    done
    log_warn ""
    log_warn "Type 'ERASE' to proceed"
    echo -n "Confirmation: "
    read -r confirmation
    
    if [[ "$confirmation" != "ERASE" ]]; then
        release_lock
        log_info "Test cancelled"
        exit 0
    fi
    
    # Initialize
    init_work_dir
    
    # Pass arguments to the worker without interpreting device names as shell code.
    local worker_command
    printf -v worker_command '%q ' bash "$SCRIPT_DIR/$SCRIPT_NAME" \
        _internal_run_tests "$ARCHIVE_OUTPUT" "${DRIVES[@]}"
    if ! tmux new-session -d -s "$SESSION_NAME" -c "$WORK_DIR" "$worker_command"; then
        release_lock
        die "Failed to start tmux session"
    fi
    release_lock
    
    echo ""
    log_info "HDD testing has started"
    log_info ""
    log_info "You can safely disconnect SSH"
    log_info ""
    log_info "Commands:"
    log_info "  Attach to session:    sudo ./$SCRIPT_NAME --attach"
    log_info "  Check status:         sudo ./$SCRIPT_NAME --status"
    echo ""
}

_internal_run_tests() {
    ARCHIVE_OUTPUT=$1
    shift
    DRIVES=("$@")
    exec {lock_fd}>"$LOCK_FILE" || die "Cannot open lock file"
    flock "$lock_fd" || die "Cannot acquire test lock"

    trap 'on_signal INT' INT
    trap 'on_signal TERM' TERM
    trap 'on_signal HUP' HUP

    local -a test_status
    # The tee side ignores terminal signals so it can finish writing the last
    # lines of partial output after Ctrl-C. Use append mode because the signal
    # handler also appends its termination marker directly to this file.
    : > "$WORK_DIR/session.log"
    run_tests 2>&1 | (trap '' INT TERM HUP; exec tee -a "$WORK_DIR/session.log")
    test_status=("${PIPESTATUS[@]}")

    # Keep handling signals during archive creation so an interrupt cannot
    # leave the partial results stranded in RAM.
    create_archive || { trap - INT TERM HUP; return 1; }
    trap - INT TERM HUP

    if is_terminated; then
        return 130
    fi
    (( test_status[0] == 0 && test_status[1] == 0 ))
}

# Main entry point
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    if [[ "${1:-}" == _internal_run_tests ]]; then
        shift
        _internal_run_tests "$@"
    else
        main "$@"
    fi
fi

#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "$0")/.." && pwd)
TEST_WORK_DIR=$(mktemp -d)
trap 'rm -f "$TEST_WORK_DIR/start-time.txt" "$TEST_WORK_DIR/start-epoch.txt" "$TEST_WORK_DIR/badblocks-test-a.txt" "$TEST_WORK_DIR/badblocks-test-b.txt" "$TEST_WORK_DIR/test-a.started" "$TEST_WORK_DIR/test-b.started" "$TEST_WORK_DIR/output" "$TEST_WORK_DIR/session.info" "$TEST_WORK_DIR/session.log" "$TEST_WORK_DIR/lock" "$TEST_WORK_DIR/hdd-test-2024-01-01-00-00-00.tar.gz" "$TEST_WORK_DIR/results with spaces.tar.gz" "$TEST_WORK_DIR/command"; rmdir "$TEST_WORK_DIR"' EXIT

source <(sed -e 's|^readonly WORK_DIR=.*|readonly WORK_DIR="$TEST_WORK_DIR"|' \
    -e 's|^readonly LOCK_FILE=.*|readonly LOCK_FILE="$TEST_WORK_DIR/lock"|' \
    "$SCRIPT_DIR/hdd-test.sh")

badblocks() {
    local device="${@: -1}" name other
    name="${device##*/}"
    [[ "$name" == test-a ]] && other=test-b || other=test-a
    : > "$TEST_WORK_DIR/$name.started"
    local attempt
    for attempt in {1..50}; do
        [[ -f "$TEST_WORK_DIR/$other.started" ]] && break
        sleep 0.1
    done
    if [[ ! -f "$TEST_WORK_DIR/$other.started" ]]; then
        echo "other test did not start" >&2
        return 2
    fi
    printf '%s progress\r%s complete\n' "$name" "$name"
    [[ "$name" != "${FAIL_DEVICE:-}" ]]
}

DRIVES=(test-a test-b)
FAIL_DEVICE=test-a
printf '%s\n' '2024-01-01 00:00:00' > "$TEST_WORK_DIR/start-time.txt"
date '+%s' > "$TEST_WORK_DIR/start-epoch.txt"
printf 'simulated session\n' > "$TEST_WORK_DIR/session.info"

if run_tests > "$TEST_WORK_DIR/output" 2>&1; then
    echo "Expected the failing drive to make the session fail" >&2
    exit 1
fi

grep -q 'test-a complete' "$TEST_WORK_DIR/badblocks-test-a.txt"
grep -q 'test-b complete' "$TEST_WORK_DIR/badblocks-test-b.txt"
grep -q '\[test-a\].*Badblocks Exit Code: 1' "$TEST_WORK_DIR/output"
grep -q '\[test-b\].*Badblocks Exit Code: 0' "$TEST_WORK_DIR/output"
grep -q '\[test-a\] test-a progress' "$TEST_WORK_DIR/output"
grep -q '\[test-b\] test-b progress' "$TEST_WORK_DIR/output"
grep -q 'One or more tests or output streams failed' "$TEST_WORK_DIR/output"

rm -f "$TEST_WORK_DIR/test-a.started" "$TEST_WORK_DIR/test-b.started"
flock() { return 0; }
if _internal_run_tests "$TEST_WORK_DIR/results with spaces.tar.gz" test-a test-b > "$TEST_WORK_DIR/output" 2>&1; then
    echo "Expected worker to propagate the failing test" >&2
    exit 1
fi
tar -tzf "$TEST_WORK_DIR/results with spaces.tar.gz" > "$TEST_WORK_DIR/output"
grep -q 'badblocks-test-a.txt' "$TEST_WORK_DIR/output"
grep -q 'badblocks-test-b.txt' "$TEST_WORK_DIR/output"
tar -xOzf "$TEST_WORK_DIR/results with spaces.tar.gz" session.log > "$TEST_WORK_DIR/output"
grep -q '\[test-b\].*Badblocks Exit Code: 0' "$TEST_WORK_DIR/output"
if create_archive > "$TEST_WORK_DIR/output" 2>&1; then
    echo "Expected existing archive to be protected" >&2
    exit 1
fi
tar -tzf "$TEST_WORK_DIR/results with spaces.tar.gz" > "$TEST_WORK_DIR/output"

rm -f "$TEST_WORK_DIR/test-a.started" "$TEST_WORK_DIR/test-b.started"
FAIL_DEVICE=
run_tests > "$TEST_WORK_DIR/output" 2>&1
grep -q '\[test-a\].*Badblocks Exit Code: 0' "$TEST_WORK_DIR/output"
grep -q '\[test-b\].*Badblocks Exit Code: 0' "$TEST_WORK_DIR/output"

validate_drive_exists() { return 0; }
readlink() { printf '/dev/same-disk\n'; }
lsblk() { printf 'disk\n'; }
is_drive_mounted() { return 1; }
is_system_disk() { return 1; }
is_in_raid_lvm_zfs() { return 1; }
is_active_swap() { return 1; }
get_drive_capacity() { printf '4096\n'; }
get_drive_model() { printf 'test\n'; }
DRIVES=(test-a test-b)
if (validate_all_drives) > "$TEST_WORK_DIR/output" 2>&1; then
    echo "Expected aliases of the same disk to be rejected" >&2
    exit 1
fi
grep -q 'Same device specified more than once' "$TEST_WORK_DIR/output"
lsblk() { printf 'part\n'; }
DRIVES=(test-a)
if (validate_all_drives) > "$TEST_WORK_DIR/output" 2>&1; then
    echo "Expected partitions to be rejected" >&2
    exit 1
fi
grep -q 'not a whole disk' "$TEST_WORK_DIR/output"

check_root() { :; }
check_dependencies() { :; }
check_tmpfs() { :; }
validate_all_drives() { :; }
acquire_lock() { :; }
release_lock() { :; }
tmux() {
    case "$1" in
        has-session) return 1 ;;
        new-session) printf '%s\n' "${@: -1}" > "$TEST_WORK_DIR/command" ;;
        *) return 1 ;;
    esac
}
main --output "$TEST_WORK_DIR" test-a test-b <<< ERASE > "$TEST_WORK_DIR/output"
grep -q '_internal_run_tests' "$TEST_WORK_DIR/command"
grep -q 'test-a test-b' "$TEST_WORK_DIR/command"
grep -q "$TEST_WORK_DIR" "$TEST_WORK_DIR/command"
echo "Parallel execution, worker handoff, and failure reporting: passed"

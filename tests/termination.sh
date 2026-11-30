#!/usr/bin/env bash
set -euo pipefail

# Verifies that Ctrl-C style interruption terminates badblocks, writes the
# termination markers, and still creates a partial-results archive.

SCRIPT_DIR=$(cd "$(dirname "$0")/.." && pwd)
TEST_WORK_DIR=$(mktemp -d)
trap 'rm -rf "$TEST_WORK_DIR"' EXIT

mkdir -p "$TEST_WORK_DIR/bin"
cat > "$TEST_WORK_DIR/bin/badblocks" <<'MOCK'
#!/usr/bin/env bash
: > "$MOCK_STARTED"
trap 'exit 143' TERM
# Keep running until the test handler terminates us.
while :; do sleep 0.1; done
MOCK
chmod +x "$TEST_WORK_DIR/bin/badblocks"

export MOCK_STARTED="$TEST_WORK_DIR/mock.started"
export PATH="$TEST_WORK_DIR/bin:$PATH"

source <(sed -e 's|^readonly WORK_DIR=.*|readonly WORK_DIR="$TEST_WORK_DIR"|' \
    -e 's|^readonly LOCK_FILE=.*|readonly LOCK_FILE="$TEST_WORK_DIR/lock"|' \
    "$SCRIPT_DIR/hdd-test.sh")

flock() { return 0; }

DRIVES=(mock-a)
printf '%s\n' '2024-01-01 00:00:00' > "$TEST_WORK_DIR/start-time.txt"
date '+%s' > "$TEST_WORK_DIR/start-epoch.txt"
printf 'simulated session\n' > "$TEST_WORK_DIR/session.info"

# Job control gives the worker its own process group so SIGINT has the same
# effect as pressing Ctrl-C in a real terminal.
set -m
(
    set +e
    _internal_run_tests "$TEST_WORK_DIR/results.tar.gz" mock-a
) > "$TEST_WORK_DIR/output" 2>&1 &
worker=$!
set +m

for _ in {1..50}; do
    [[ -f "$MOCK_STARTED" ]] && break
    sleep 0.1
done
if [[ ! -f "$MOCK_STARTED" ]]; then
    echo "Mock badblocks did not start" >&2
    exit 1
fi

kill -INT -"$worker" 2>/dev/null || kill -INT "$worker"

exit_code=0
wait "$worker" || exit_code=$?

[[ $exit_code -eq 130 ]] || {
    echo "Expected exit code 130, got $exit_code" >&2
    cat "$TEST_WORK_DIR/output" >&2
    exit 1
}

grep -q 'TEST TERMINATED' "$TEST_WORK_DIR/session.log"
grep -q 'Status: TERMINATED' "$TEST_WORK_DIR/termination.txt"
grep -q 'Signal: SIGINT' "$TEST_WORK_DIR/termination.txt"
grep -q 'Status: TERMINATED' "$TEST_WORK_DIR/session.info"
grep -q 'Testing Terminated (partial results)' "$TEST_WORK_DIR/output"
grep -q '\[mock-a\] Result: TERMINATED' "$TEST_WORK_DIR/output"

[[ -f "$TEST_WORK_DIR/results.tar.gz" ]] || {
    echo "Expected an archive containing the partial results" >&2
    exit 1
}

tar -tzf "$TEST_WORK_DIR/results.tar.gz" > "$TEST_WORK_DIR/archive-list"
grep -q 'session.log' "$TEST_WORK_DIR/archive-list"
grep -q 'termination.txt' "$TEST_WORK_DIR/archive-list"
grep -q 'badblocks-mock-a.txt' "$TEST_WORK_DIR/archive-list"

tar -xOzf "$TEST_WORK_DIR/results.tar.gz" session.log |
    grep -q 'TEST TERMINATED'
tar -xOzf "$TEST_WORK_DIR/results.tar.gz" termination.txt |
    grep -q 'Signal: SIGINT'

echo "Graceful termination, partial logs, and archive creation: passed"

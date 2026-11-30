# Technical Specification - HDD Test Script

## 1. Overview

The HDD Test Script is a production-grade Bash utility for comprehensive destructive testing of one or more hard disk drives. It is designed to:

- Perform simultaneous testing of multiple drives
- Collect SMART information before and after testing
- Monitor drive temperature in real-time
- Generate comprehensive test reports
- Create archival results in RAM with persistent backup
- Run independently via tmux for detached SSH sessions
- Provide multiple interfaces for status checking and result review

## 2. Architecture

### 2.1 Process Model

```
Main Script
├── Argument Parsing
├── Validation
│   ├── Root check
│   ├── Dependency check
│   ├── Drive validation
│   └── Lock acquisition
├── Confirmation
└── tmux Session
    └── Internal Process
        ├── SMART Collection (Before)
        ├── Parallel Drive Testing
        │   ├── Drive 1
        │   │   ├── Badblocks Process
        │   │   └── Temperature Monitor
        │   ├── Drive 2
        │   │   ├── Badblocks Process
        │   │   └── Temperature Monitor
        │   └── Drive N
        │       ├── Badblocks Process
        │       └── Temperature Monitor
        ├── SMART Collection (After)
        ├── Result Evaluation
        ├── Archive Creation
        └── Cleanup
```

### 2.2 Directory Structure

```
/run/hdd-test/
├── session.info              # Session metadata and configuration
├── status                    # Current status file
├── summary.txt               # Overall test summary
├── session.log               # Complete session output
│
├── sda/                      # Drive-specific directory
│   ├── metadata.txt          # Drive ID, model, serial, timing
│   ├── smart-before.txt      # SMART data before test
│   ├── smart-after.txt       # SMART data after test
│   ├── temperature.csv       # Time-series temperature data
│   ├── badblocks.txt         # Badblocks test output
│   ├── badblocks.pid         # (temporary) Badblocks process ID
│   ├── process.pid           # (temporary) Process ID for monitors
│   └── result.txt            # Final result classification
│
└── [other drives...]
```

### 2.3 Communication Channels

The script uses multiple mechanisms for status and progress reporting:

| Channel | Purpose | Usage |
|---------|---------|-------|
| File system | Persistent logging | Drive results, metadata |
| /run tmpfs | Intermediate logging | Real-time session output |
| tmux panes | Live monitoring | Real-time test observation |
| Exit codes | Script return status | Error handling |
| stdout/stderr | User feedback | Status messages, confirmations |

## 3. Operation Modes

### 3.1 Test Mode (Default)

```bash
sudo ./hdd-test.sh [OPTIONS] DRIVE [DRIVE...]
```

Performs full destructive testing workflow:
1. Validates all inputs and drives
2. Displays warning and requires confirmation
3. Creates tmux session
4. Runs tests in background
5. Detaches and provides reconnection instructions

### 3.2 Status Mode

```bash
sudo ./hdd-test.sh --status
```

Displays current test status by attaching to tmux session temporarily.

### 3.3 Attach Mode

```bash
sudo ./hdd-test.sh --attach
```

Attaches user's terminal to running tmux session for live monitoring.

### 3.4 Results Mode

```bash
sudo ./hdd-test.sh --results
```

Displays summary of completed tests from `/run/hdd-test/summary.txt`.

### 3.5 Export Mode

```bash
sudo ./hdd-test.sh --export PATH
```

Copies completed test archive from RAM to specified persistent location.

## 4. Validation and Safety

### 4.1 Pre-Flight Checks

| Check | Purpose | Action on Failure |
|-------|---------|------------------|
| Root privileges | Requires elevated access | Die with error message |
| Dependencies | Validates tool availability | Die with list of missing tools |
| Tmpfs at /run | Confirms RAM-based logging | Die with error message |
| /run space | Verifies sufficient RAM available | Die if < 10MB available |
| Drive existence | Confirms drive is present | Log error, skip drive |
| Mount status | Rejects mounted drives/partitions | Log error, reject drive |
| System disk | Prevents erasing boot disk | Log error, reject drive |
| RAID/LVM/ZFS | Prevents damaging arrays/pools | Log error, reject drive |
| Active swap | Prevents interrupting swap | Log error, reject drive |
| Archive destination | Validates write permissions | Die with error message |
| Existing files | Prevents accidental overwrite | Die with error message |
| Existing session | Prevents concurrent tests | Die with instructions |

### 4.2 Lock Mechanism

**File**: `/run/hdd-test.lock`

**Implementation**: POSIX file locking using `flock()`

**Behavior**:
- Acquired at script start if testing
- Held until all tests complete
- Released on abnormal exit (via trap)
- Prevents duplicate concurrent sessions
- Non-blocking check to provide clear error messages

```bash
exec {lock_fd}>"$LOCK_FILE"
flock -n $lock_fd  # Non-blocking acquire
```

### 4.3 User Confirmation

Before test execution, script requires explicit confirmation:

```
Type 'ERASE' to proceed (all lowercase)
Confirmation: ERASE
```

**Requirements**:
- Exact match (case-sensitive)
- Must be typed by operator
- No default or bypass available
- Prevents accidental execution

## 5. Drive Testing Process

### 5.1 Single Drive Flow

```
start
├── Collect initial SMART data
├── Launch badblocks process
├── Launch temperature monitor (background)
│   └── Every 60 seconds: read temperature, write CSV
├── Wait for badblocks to complete
├── Terminate temperature monitor
├── Collect final SMART data
├── Evaluate result
│   ├── Check badblocks exit code
│   ├── Check for temperature abort
│   ├── Compare SMART attributes
│   └── Classify result (PASS/FAIL/INCOMPLETE/ERROR)
└── end
```

### 5.2 Parallel Multi-Drive Testing

All drives execute the above flow in parallel:

```bash
# In bash:
for drive in sda sdb sdc; do
    (
        # Individual drive flow
    ) &
done
wait  # for all background processes
```

**Independence**:
- Each drive has independent badblocks process
- Each drive has independent temperature monitoring
- Failure of one drive doesn't affect others
- Each drive has separate log directory
- Processes communicate only via file system

### 5.3 Badblocks Configuration

**Command**: 
```
badblocks -wsv -b 4096 -c 1024 /dev/sda
```

**Options**:
| Option | Value | Meaning |
|--------|-------|---------|
| `-w` | — | Write test (destructive) |
| `-s` | — | Show progress |
| `-v` | — | Verbose output |
| `-b` | 4096 | Block size in bytes |
| `-c` | 1024 | Batch size (blocks per pass) |

**Test Patterns** (write mode default):
1. Write 0xAA pattern, read and verify
2. Write 0x55 pattern, read and verify  
3. Write all zeros, read and verify
4. Write all ones, read and verify

**Timing**:
- Each pattern: ~25% of total test time (4 passes)
- Large drives can require 24-72 hours
- Each pass includes both write and read verification

**Exit Codes**:
| Code | Meaning |
|------|---------|
| 0 | Success, no bad blocks |
| 1 | Bad blocks detected |
| > 1 | Fatal error (e.g., device error) |
| 143/144 | Terminated by signal |

## 6. Temperature Monitoring

### 6.1 Per-Drive Monitoring

Each drive gets independent temperature monitoring process:

```bash
monitor_temperature() {
    # Initialize CSV
    # Loop while badblocks running:
    #   Sleep 60 seconds
    #   Read temperature via smartctl
    #   Write to CSV
    #   Check thresholds
    #   Terminate badblocks if critical
}
```

### 6.2 Temperature Data Source

**Primary method**: `smartctl -a /dev/sda | grep -i temperature`

**Attribute names** (varies by drive):
- Current Drive Temperature
- Temperature Celsius
- Temperature_Celsius
- Drive Temperature

**Fallback**: Returns "0" if temperature not available

### 6.3 Temperature Thresholds

| State | Temperature | Action |
|-------|-------------|--------|
| Normal | < 45°C | Continue testing (default) |
| Warning | 45-49°C | Log warning, continue |
| Abort | ≥ 50°C | Terminate badblocks, mark INCOMPLETE |

**Configurable**:
```bash
--temp-warn 50     # Adjust warning threshold
--temp-abort 60    # Adjust abort threshold
```

### 6.4 Temperature CSV Format

```csv
timestamp,temperature_c,status
2026-11-19 12:00:00,35,INITIAL
2026-11-19 12:01:00,38,NORMAL
2026-11-19 12:45:00,50,CRITICAL
```

## 7. SMART Data Collection

### 7.1 Before Test

**Command**: `smartctl -a /dev/sda`

**Collection**: Performed for each drive before badblocks starts

**Storage**: `{DRIVE_DIR}/smart-before.txt`

**Purpose**: 
- Baseline for comparison
- Verify initial drive health
- Identify pre-existing issues

### 7.2 After Test

**Command**: `smartctl -a /dev/sda`

**Collection**: Performed after badblocks completes

**Storage**: `{DRIVE_DIR}/smart-after.txt`

**Purpose**:
- Identify new drive issues
- Measure degradation
- Verify drive handled stress

### 7.3 SMART Attribute Analysis

**Concerning Attributes**:
- `Reallocated_Sector_Ct` - Remapped defective sectors
- `Offline_Uncorrectable` - Unrecoverable sectors
- `Current_Pending_Sector` - Sectors awaiting reallocation
- `UDMA_CRC_Error_Count` - Communication errors

**Comparison Logic**:
```
For each concerning attribute:
  value_before = extract from smart-before.txt
  value_after = extract from smart-after.txt
  if value_after > value_before:
    Mark result FAIL
```

## 8. Result Classification

### 8.1 Classification Rules

```
PASS:
  ✓ badblocks exit code == 0
  ✓ No temperature abort
  ✓ All SMART attributes unchanged or improved
  
FAIL:
  ✓ badblocks exit code != 0 AND output shows errors
  ✓ OR any SMART attribute increased significantly
  ✗ PASS condition met
  
INCOMPLETE:
  ✓ badblocks exit code != 0 (non-fatal)
  ✓ OR temperature abort occurred
  ✓ OR SIGTERM received (manual termination)
  ✗ FAIL condition met
  
ERROR:
  ✓ badblocks did not complete
  ✓ OR infrastructure issue occurred
  ✓ OR log files missing
```

### 8.2 Result File Format

**Location**: `{DRIVE_DIR}/result.txt`

**Format**:
```
Drive: /dev/sda
Status: PASS|FAIL|INCOMPLETE|ERROR
Reason: [detailed reason]
Timestamp: [completion time]
```

**Example - PASS**:
```
Drive: /dev/sda
Status: PASS
Reason: No issues detected
Timestamp: 2026-11-20 03:45:00
```

**Example - FAIL**:
```
Drive: /dev/sda
Status: FAIL
Reason: Badblocks detected read/write errors (exit code: 1)
Timestamp: 2026-11-20 03:45:00
```

**Example - INCOMPLETE**:
```
Drive: /dev/sda
Status: INCOMPLETE
Reason: Test aborted due to critical temperature
Timestamp: 2026-11-20 03:45:00
```

## 9. Archive Creation

### 9.1 Archive Workflow

```
1. Create temporary staging directory
2. Copy /run/hdd-test/* to staging
3. Create top-level directory: hdd-test-YYYYMMDD-HHMMSS
4. Create .tar.gz in /run (RAM)
5. Validate archive integrity
6. Copy to destination
7. Verify copy success
8. Clean up staging directory
```

### 9.2 Filename Format

**Pattern**: `hdd-test-YYYYMMDD-HHMMSS.tar.gz`

**Example**: `hdd-test-20261119-203000.tar.gz`

**Timestamp**: Local time when archive is created

### 9.3 Archive Contents

```
hdd-test-20261119-203000/
├── session.info
├── summary.txt
└── [DRIVE]/
    ├── metadata.txt
    ├── smart-before.txt
    ├── smart-after.txt
    ├── temperature.csv
    ├── badblocks.txt
    └── result.txt
```

### 9.4 Destination Selection

**Default**: User's home directory
```bash
user=$(get_original_user)
home_dir=$(eval echo "~$user")
destination="$home_dir/hdd-test-20261119-203000.tar.gz"
```

**Custom**: Via `--output PATH` option
```bash
--output /mnt/backup/hdd-test.tar.gz
```

**Validation**:
- Destination directory must exist
- Must have write permissions
- Must not overwrite existing file
- Must be on persistent storage (not /run)

### 9.5 Archive Preservation

**RAM Archive**: `/run/hdd-test-*.tar.gz`
- Kept until successfully copied to destination
- If copy fails, RAM archive preserved for manual recovery
- Administrator alerted with `/run` path

**Destination Archive**: User-specified or home directory
- Primary backup copy
- Must persist after script completion
- Safe to clear `/run` after verification

## 10. tmux Session Management

### 10.1 Session Configuration

**Session Name**: `hdd-test`

**Window Name**: `hdd-test` (default)

**Working Directory**: `/run/hdd-test`

**Logging**: `{WORK_DIR}/session.log`

### 10.2 Session Lifecycle

```
Create:    tmux new-session -d -s hdd-test
Detach:    Script exits, user disconnects
Attach:    sudo ./hdd-test.sh --attach
Reattach:  tmux attach-session -t hdd-test
Cleanup:   Session persists after test completion for review
```

### 10.3 Session Commands

```bash
# Start test (creates session)
sudo ./hdd-test.sh sda sdb

# Attach to session
tmux attach-session -t hdd-test

# Check session status
tmux list-sessions
tmux display-message -t hdd-test -p "#{pane_title}"

# View session output
tmux capture-pane -t hdd-test -p
tmux capture-pane -t hdd-test -p | head -n 100

# Customize display
tmux send-keys -t hdd-test "tail -f /run/hdd-test/session.log" Enter

# Terminate session
tmux kill-session -t hdd-test
```

## 11. Error Handling

### 11.1 Non-Fatal Errors

| Error | Handling | Recovery |
|-------|----------|----------|
| SMART collection fails | Log warning | Continue testing |
| Temperature unavailable | Assume normal | Continue testing |
| Partial log loss | Log what's available | Archive partial results |
| Archive copy fails | Preserve RAM archive | Provide RAM path to user |

### 11.2 Fatal Errors

| Error | Handling | Recovery |
|-------|----------|----------|
| Root not available | Die | Re-run with sudo |
| Missing dependency | Die with list | Install tools |
| Insufficient /run space | Die | Free space or reboot |
| Invalid drives | Die with details | Verify drive names |
| Existing session | Die | Attach to existing or wait |
| Lock acquisition fails | Die | Check for stale lock |

### 11.3 Trap Handling

Script uses bash traps for cleanup:

```bash
trap "release_lock; exit 1" EXIT   # Release lock on abnormal exit
trap - EXIT                         # Remove trap before normal exit
```

## 12. Performance Characteristics

### 12.1 Resource Utilization

| Resource | Typical Usage |
|----------|--------------|
| CPU | High during badblocks (all cores) |
| Memory | < 100MB (logs and buffers) |
| I/O | Very high (sustained writes) |
| /run space | Grows with test duration |
| Network | Minimal (logging only) |

### 12.2 Timing

| Drive Size | Est. Duration |
|-----------|---------------|
| 1 TB | 4-8 hours |
| 2 TB | 8-16 hours |
| 4 TB | 16-32 hours |
| 8 TB | 32-64 hours |

Variables:
- Drive performance (RPM, interface)
- System load
- Drive temperature management
- Block device queue depth

### 12.3 Parallelism

**Concurrent Drives**: N drives can test simultaneously

**Resource Scaling**:
- CPU: Scales linearly with N drives
- I/O: May be bottlenecked by storage subsystem
- Memory: Scales sublinearly (shared overhead)
- Logging: Scales linearly (separate per-drive)

## 13. Security Considerations

### 13.1 Data Destruction

**Warning**: This script performs irreversible data destruction
- No recovery possible
- No dry-run mode
- Requires explicit confirmation
- Requires root privileges

### 13.2 Access Control

**Root requirement**: Prevents unauthorized drive testing

**Confirmation requirement**: Prevents accidental execution

**Drive filtering**: Prevents testing system/critical disks

## 14. Limitations

1. **No resume capability**: Interrupted test must restart
2. **No dry-run mode**: Cannot preview without executing
3. **No selective recovery**: Entire archive is recovered or nothing
4. **tmux dependency**: Requires tmux for detached execution
5. **Badblocks only**: Does not use SMART self-tests
6. **Linear scanning**: Tests sequential sectors
7. **No RAID awareness**: Can damage RAID arrays if misconfigured

## 15. Exit Codes

| Code | Meaning |
|------|---------|
| 0 | Success (help displayed or test completed) |
| 1 | Error (validation failed, bad arguments, etc.) |

## 16. Configuration Defaults

| Setting | Value | Justification |
|---------|-------|---------------|
| Badblocks mode | `-wsv -b 4096 -c 1024` | Comprehensive destructive test |
| Temperature warning | 45°C | Early detection |
| Temperature abort | 50°C | Prevent overheating |
| Monitor interval | 60 seconds | Balance responsiveness/overhead |
| RAM directory | `/run/hdd-test` | Tmpfs for fast I/O |
| Session name | `hdd-test` | Clear identification |
| Archive format | `.tar.gz` | Compression + universal support |

---

**Last Updated**: 2026-11-20  
**Version**: 1.0

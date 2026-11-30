# HDD Destructive Testing Script

A lightweight Bash script for running badblocks destructive testing on hard disk drives with tmux integration, allowing safe SSH disconnection during tests.

## Features

- **Badblocks Testing**: Four-pattern write mode test (`badblocks -wsv`)
- **Parallel Testing**: Runs one badblocks process per specified drive
- **tmux Integration**: Runs independently in tmux, allowing SSH disconnection during testing
- **Real-time Output**: All badblocks output is displayed in the terminal as it happens
- **RAM-Based Logging**: All intermediate logs stored in `/run` to avoid SD card wear
- **Timing Information**: Start time, end time, and elapsed time are displayed
- **Graceful Interruption**: `Ctrl-C` stops badblocks, marks partial results as `TERMINATED`, and still creates an archive
- **Archive Generation**: Automatic timestamped `.tar.gz` archive with all results
- **Locking Mechanism**: Prevents concurrent test sessions
- **Pre-flight Checks**: Checks privileges, dependencies, device type and some signs of devices being in use

## Requirements

### Dependencies

The script requires the following tools to be installed:

- `badblocks` - Block device testing tool
- `tmux` - Terminal multiplexer
- `tar` - Archive creation
- `lsblk` - Block device listing
- `findmnt` - Mount point information
- `flock` - File-based locking
- Standard Unix utilities: `mount`, `grep`, etc.

### System Requirements

- **Root privileges**: Script must be run with `sudo`
- **tmpfs at /run**: Directory must be mounted as tmpfs or ramfs
- **Sufficient RAM**: Minimum 10MB available in `/run`
- **tmux support**: System must support tmux sessions
- **Drive requirements**: 
  - Drives must not be mounted
  - Drives must not be active swap
  - Drives must not be system disk
  - Drives must not be part of RAID/LVM/ZFS
  - Each argument must be a distinct whole disk, not a partition

## Installation

1. Copy the script to your desired location:
```bash
sudo cp hdd-test.sh /usr/local/bin/
sudo chmod +x /usr/local/bin/hdd-test.sh
```

2. Verify dependencies are installed:
```bash
sudo apt-get install e2fsprogs tmux  # Debian/Ubuntu
sudo yum install e2fsprogs tmux      # RHEL/CentOS
```

## Development Tests

The test scripts mock badblocks, so they do not need real drives:

```bash
bash tests/parallel.sh
bash tests/termination.sh
```

`tests/termination.sh` simulates a long-running test, sends SIGINT, and checks
that the partial logs, `TERMINATED` markers, and archive are all produced
correctly.

## Usage

### Basic Syntax

```bash
sudo ./hdd-test.sh [OPTIONS] DRIVE [DRIVE...]
sudo ./hdd-test.sh --status
sudo ./hdd-test.sh --attach
sudo ./hdd-test.sh --help
```

### Examples

#### Test a single drive
```bash
sudo ./hdd-test.sh sda
```

#### Test multiple drives simultaneously
```bash
sudo ./hdd-test.sh sda sdb sdc
```

#### Specify custom archive destination (directory)
```bash
sudo ./hdd-test.sh --output /mnt/backup sda sdb
```

#### Check status of running test
```bash
sudo ./hdd-test.sh --status
```

#### Attach to running session
```bash
sudo ./hdd-test.sh --attach
```

#### Display help
```bash
sudo ./hdd-test.sh --help
```

## Command-Line Options

| Option | Description | Default |
|--------|-------------|---------|
| `--output PATH` | Specify archive destination directory (or file path) | `~/hdd-test-*.tar.gz` |
| `--status` | Display current test status | — |
| `--attach` | Attach to running tmux session | — |
| `--help` | Display help message | — |

## Pre-Flight Checks

The script performs checks before testing begins. These are not a guarantee that a disk is safe to erase; independently verify the disks, their partitions, mounts, swap, RAID, LVM and ZFS usage before confirming:

1. **Root Privileges**: Verifies script is run with sudo
2. **Dependencies**: Checks all required tools are available
3. **Tmpfs Verification**: Confirms `/run` is tmpfs with sufficient space
4. **Drive Existence**: Verifies each drive exists as a block device
5. **Device Type**: Requires distinct whole disks
6. **Mount Status**: Checks for mounted drives or partitions
7. **System Disk**: Checks the system boot disk
8. **Storage Use**: Checks for active swap and some RAID/LVM/ZFS configurations
9. **Archive Destination**: Validates destination directory exists
10. **Lock Status**: Prevents concurrent test sessions
11. **User Confirmation**: Requires typing "ERASE" before proceeding

## Testing Procedure

The script runs badblocks in destructive 4-pattern write mode on all specified drives in parallel:

1. **Timing**: Start time is recorded
2. **Output Display**: All badblocks output is shown in real-time in the tmux session
3. **Parallel Testing**: Each drive runs independently; shared output is prefixed with its drive name
4. **Logging**: Output is both displayed and saved to log files in `/run/hdd-test/`
5. **Completion**: End time is displayed when testing finishes
6. **Archive**: All results are automatically archived to a tar.gz file

### Output Format

Each drive test displays output like:
```
[sda] Testing /dev/sda; Start Time: YYYY-MM-DD HH:MM:SS
[sda] badblocks progress
[sdb] badblocks progress
[sda] End Time: YYYY-MM-DD HH:MM:SS; Badblocks Exit Code: 0
[sda] Result: PASS
[sda] Elapsed: 3600 seconds
```

### Interrupting a Test

Attach to the tmux session and press `Ctrl-C`. The script will:

1. Terminate the running badblocks processes
2. Append a `TEST TERMINATED` report to `session.log`
3. Write `termination.txt` with the signal and termination time
4. Mark each drive result as `TERMINATED` instead of `PASS` or `FAIL`
5. Archive the partial logs (the archive is still created)

The worker exits with status `130` when interrupted. Partial results are useful for checking the log format and archive contents, but they cannot prove drive health.

## Results Interpretation

### Badblocks Exit Codes

- **0**: Badblocks exited successfully; inspect its output for reported bad blocks.
- **Non-zero**: Badblocks encountered an error or was interrupted.
- **130**: The test session was interrupted (partial results were archived).

Per-drive results are reported as `PASS`, `FAIL`, or `TERMINATED`. A `TERMINATED` drive was stopped before its test completed, so its health is unknown. The detailed badblocks output is saved and archived for review.

## Logging and Archiving

### Intermediate Logs (RAM-based)

All intermediate logs are stored in `/run/hdd-test/`:

```
/run/hdd-test/
├── session.info              # Session metadata
├── start-time.txt            # Test start time
├── start-epoch.txt           # Start time in seconds
├── session.log               # Complete session output
├── badblocks-sda.txt         # Badblocks output for sda
├── badblocks-sdb.txt         # Badblocks output for sdb
├── termination.txt           # Signal and time (only if interrupted)
└── ...
```

### Archive Creation

After testing completes, the script:

1. Selects the current session's logs
2. Compresses them into a `.tar.gz` archive in RAM
3. Copies archive to specified destination (default: user's home directory)
4. Prevents accidental overwriting of existing files
5. Preserves RAM archive if destination copy fails

### Archive Filename Format

```
hdd-test-YYYY-MM-DD-HH-MM-SS.tar.gz
```

Example: `hdd-test-2026-11-20-14-30-00.tar.gz`

### Archive Contents

```
session.info
start-time.txt
start-epoch.txt
session.log
badblocks-sda.txt
badblocks-sdb.txt
termination.txt   # included only when the test was interrupted
```

## tmux Session Management

The script uses tmux for background execution, allowing you to:

- Disconnect SSH without interrupting testing
- Reconnect and check progress anytime
- View real-time output of testing processes

### tmux Commands

```bash
# Start a new test session
sudo ./hdd-test.sh sda sdb

# Attach to running session
sudo ./hdd-test.sh --attach
# OR
tmux attach-session -t hdd-test

# Check session status
sudo ./hdd-test.sh --status
# OR
tmux capture-pane -t hdd-test -p

# View session in split panes (after attaching)
# Press Ctrl+B, then %  (vertical split)
# Press Ctrl+B, then "  (horizontal split)
# Press Ctrl+B, then o  (switch between panes)

# Detach from session
# Press Ctrl+B, then d
```

### Monitoring in Terminal

```bash
# View main session output in real-time
tail -f /run/hdd-test/session.log

# View badblocks output for specific drive
tail -f /run/hdd-test/badblocks-sda.txt

# Check current status
cat /run/hdd-test/session.info
```

## Safety Considerations

### Destructive Testing

**WARNING**: This script performs a **destructive four-pattern write test** that completely erases all data on specified drives. There is no recovery possible.

- Always specify the correct drives
- Never include the system drive in the drive list
- Verify drives are not mounted
- Ensure no important data remains
- Confirm by typing "ERASE" before proceeding

### Preventing Accidents

The script includes checks, but they cannot detect every storage configuration. Verify devices independently before confirming:

1. Mandatory root privileges requirement
2. Checks for mounted drives
3. Checks the system disk
4. Checks for RAID/LVM/ZFS use
5. Checks for active swap
6. Requires explicit "ERASE" confirmation
7. Prevents concurrent test sessions with locking
8. Validates all drives before proceeding

### Error Handling

If a drive fails during testing:

1. Badblocks will report the failure with its exit code
2. The failed drive's output is preserved in the logs
3. The archive still generates with complete results
4. All other tests continue normally

## Configuration

### Archive Destination

By default, archives are created in the invoking user's home directory. To specify a custom destination:

```bash
# Custom directory path
sudo ./hdd-test.sh --output /mnt/backup sda

# Custom file path
sudo ./hdd-test.sh --output /mnt/backup/my-test.tar.gz sda
```

## Troubleshooting

### "This script must be run as root"
Solution: Use `sudo` to execute the script
```bash
sudo ./hdd-test.sh sda
```

### "Missing required dependencies"
Solution: Install missing tools
```bash
sudo apt-get install e2fsprogs tmux  # Debian/Ubuntu
```

### "/run has insufficient available space"
Solution: Free up RAM or reboot to clear temporary files
```bash
df -h /run
```

### "Drive /dev/sda is currently mounted"
Solution: Unmount the drive before testing
```bash
sudo umount /dev/sda
# If partition is mounted
sudo umount /dev/sda1
```

### "Test session already running"
Solution: Either attach to existing session or wait for completion
```bash
sudo ./hdd-test.sh --attach    # Attach to running test
sudo ./hdd-test.sh --status    # Check status
```

### Archive not created or copied
Check the working directory:
```bash
ls -la /run/hdd-test/
df /run/hdd-test/
# Check RAM archive
ls -lh /run/hdd-test/hdd-test-*.tar.gz
```

## Performance Considerations

### Badblocks Performance

The destructive four-pattern test takes approximately:
- **Small drives** (< 1TB): 4-8 hours
- **Medium drives** (1-4TB): 8-24 hours
- **Large drives** (> 4TB): 24-72 hours

Actual time depends on:
- Drive capacity
- Drive performance
- System load
- Block device performance

### RAM Usage

The script uses minimal RAM for logging:
- Session metadata: < 1MB
- Per-drive logs: varies with badblocks output
- Archive compression: Performed in-place

### CPU Usage

- Badblocks: High CPU usage during read verification phases
- Archive creation: Moderate during compression

## Examples

### Complete Testing Workflow

```bash
# 1. Identify your drives
lsblk

# 2. Start testing (after verifying drives are correct!)
sudo ./hdd-test.sh sda sdb

# 3. Type ERASE when prompted
ERASE

# 4. Disconnect SSH while testing continues
# Press Ctrl+D or close terminal

# 5. Later, reconnect and check status
ssh user@host
sudo ./hdd-test.sh --status

# 6. Attach to view real-time output
sudo ./hdd-test.sh --attach

# 7. When complete, view results
ls -lh ~/hdd-test-*.tar.gz
```

### Testing With Custom Output Location

```bash
# Test with custom archive destination
sudo ./hdd-test.sh --output /mnt/backup sda sdb

# View archive
tar -tzf /mnt/backup/hdd-test-*.tar.gz | head -20
```

### Analyzing Results

```bash
# Extract and examine results
tar -xzf ~/hdd-test-2026-11-20-14-30-00.tar.gz

# View drive-specific output
cat badblocks-sda.txt

# Check for errors
grep -i "error" badblocks-sda.txt

# Check exit code from session log
grep "Exit Code" session.log
```

## Implementation Notes

### RAM-Based Storage

All intermediate logs are stored in `/run/hdd-test/` which is typically a tmpfs mount. This minimizes write cycles to the SD card on systems like DietPi with HC4 boards.

### Archive Naming

Archives are named with the timestamp of the test start time for consistent reference and to avoid accidental overwrites.

### Parallel Drive Testing

Each specified drive runs in its own process. Live output is labeled by drive and each drive has a separate log. The script waits for all processes before archiving; a failure on one drive does not stop the others. Shared controllers or limited power can reduce the benefit of parallel testing.

### Lock Mechanism

The script uses a file lock at `/run/hdd-test.lock` to prevent concurrent executions:

- Lock is acquired at start
- Lock is held until all tests complete
- Lock is released even if script exits abnormally
- Prevents duplicate test sessions

## Version History

- **2.1** (2026-11-30): Graceful interruption
  - `Ctrl-C` terminates badblocks and archives partial results
  - Termination marker (`termination.txt`) and `TERMINATED` results
  - Worker exits with status 130 when interrupted

- **2.0** (2026-11-20): Simplified version
  - Badblocks only (no SMART monitoring)
  - Real-time output display in tmux
  - Parallel drive testing
  - Timing information
  - Simplified archive creation
  - Removed temperature monitoring

- **1.0** (2026-11-20): Initial release
  - Complex multi-drive parallel testing
  - Temperature monitoring
  - SMART data collection
  - Complex result evaluation

## License

This script is provided as-is for HDD testing purposes.

## Support

For issues or questions:
1. Check troubleshooting section
2. Review logs in `/run/hdd-test/`
3. Verify dependencies are installed
4. Consult badblocks documentation

---

**Last Updated**: 2026-11-20  
**Version**: 2.0

# Quick Start Guide

## 5-Minute Setup

### 1. Verify Dependencies

```bash
# Check if required tools are installed
which badblocks tmux tar lsblk findmnt flock

# If any are missing, install them:
sudo apt-get install e2fsprogs tmux  # Debian/Ubuntu
sudo yum install e2fsprogs tmux      # RHEL/CentOS
```

### 2. Identify Your Drives

```bash
lsblk
# Output might look like:
# sda      8:0    0 931.5G  0 disk
# sdb      8:16   0   1.8T  0 disk
```

### 3. Make Script Executable

```bash
chmod +x hdd-test.sh
```

## Basic Test (Single Drive)

```bash
# Start testing /dev/sda
sudo ./hdd-test.sh sda

# When prompted: Type ERASE (uppercase) and press Enter
# Confirmation: ERASE

# Script will:
# - Perform pre-flight checks
# - Create a tmux session
# - Detach and show you the commands to use
# - You can safely disconnect SSH
```

## Basic Test (Multiple Drives)

```bash
# Test three drives in parallel
sudo ./hdd-test.sh sda sdb sdc

# Type ERASE when prompted
# Script starts and detaches
```

## Monitoring Your Test

### Check Status
```bash
sudo ./hdd-test.sh --status
```

### Attach to Live Session
```bash
sudo ./hdd-test.sh --attach
# Now you can see real-time badblocks output
# Press Ctrl+B, then D to detach
```

### View Real-Time Logs (from another SSH session)
```bash
# View badblocks output for a specific drive
tail -f /run/hdd-test/badblocks-sda.txt

# View overall session log
tail -f /run/hdd-test/session.log

# Check session info
cat /run/hdd-test/session.info
```

## After Testing

### Archive Location
```bash
# Archive is automatically created in your home directory:
ls -lh ~/hdd-test-*.tar.gz

# Example: ~/hdd-test-2026-11-20-14-30-00.tar.gz
```

### View Archive Contents
```bash
tar -tzf ~/hdd-test-2026-11-20-14-30-00.tar.gz
```

### Extract Full Results
```bash
mkdir results
tar -xzf ~/hdd-test-2026-11-20-14-30-00.tar.gz -C results
cd results

# View badblocks output for specific drive
cat badblocks-sda.txt

# Check for errors
grep -i "error" badblocks-sda.txt

# Check exit code
grep "Exit Code" session.log
```

## Common Scenarios

### Test Takes Longer Than Expected
```bash
# This is normal! Large drives can take 24-72 hours
# Monitor progress by attaching:
sudo ./hdd-test.sh --attach

# Or check the log file size:
sudo ls -lh /run/hdd-test/badblocks-sda.txt
```

### Need to Stop a Test
```bash
# 1. Attach to session:
sudo ./hdd-test.sh --attach

# 2. Press Ctrl+C
# badblocks is stopped, the session is marked TERMINATED,
# and the partial logs are still archived.
```

The archive then contains `termination.txt` and `session.log` with a
`TEST TERMINATED` section. Partial results are useful for validating the
output format, but they do not prove drive health. The worker exits with
status `130`.

### Want to Keep Testing System Running
```bash
# After detaching from tmux, SSH session can close
# Server will continue testing
# Reconnect anytime and check progress:
ssh user@host
sudo ./hdd-test.sh --status
sudo ./hdd-test.sh --attach
```

### Custom Archive Destination
```bash
# Save results to external drive or backup location
sudo ./hdd-test.sh --output /mnt/backup sda sdb
```

## Expected Timing

| Drive Size | Approximate Duration |
|-----------|---------------------|
| < 1 TB | 4-8 hours |
| 1-4 TB | 8-24 hours |
| 4-8 TB | 24-48 hours |
| > 8 TB | 48-72 hours |

**Note**: Times vary based on drive speed and system load. Badblocks performs 4 complete passes (write, read, write pattern, read pattern).

## Understanding Badblocks Exit Codes

Badblocks provides an exit code at the end of testing:

- **0**: Badblocks exited successfully; inspect its output for bad blocks.
- **Non-zero**: Badblocks failed or was interrupted.
- **130**: The session was interrupted with `Ctrl-C`; partial results were archived.

Per-drive results are reported as `PASS`, `FAIL`, or `TERMINATED`.

The detailed output file shows exactly what errors occurred, if any.

### Checking Results
```bash
# After extracting archive:
tail -20 results/badblocks-sda.txt

# Exit codes are recorded in results/session.log
```

## Troubleshooting

### "This script must be run as root"
```bash
# Use sudo
sudo ./hdd-test.sh sda
```

### "Drive /dev/sda is currently mounted"
```bash
# Unmount first
sudo umount /dev/sda
```

### "/run has insufficient available space"
```bash
# Check available space
df -h /run

# Reboot if needed to clear temporary files
sudo reboot
```

### "Test session already running"
```bash
# Either attach to it:
sudo ./hdd-test.sh --attach

# Or check what's running:
sudo ./hdd-test.sh --status
```

### "Missing required dependencies"
```bash
# Install badblocks and tmux
sudo apt-get install e2fsprogs tmux
```

## Pro Tips

1. **Run at off-peak hours**: Badblocks uses significant I/O and CPU
2. **Monitor in real-time**: Use `tail -f /run/hdd-test/badblocks-*.txt` from another terminal
3. **Detach safely**: Use Ctrl+B then D to detach from tmux (not Ctrl+C)
4. **Multiple drives**: Tests run in parallel; live output is labeled by drive
5. **Copy archives**: Back up results to multiple locations
6. **Check exit codes**: Review the exit code in session.log to understand results

## Safety Reminders

⚠️ **This script ERASES all data on specified drives!**

Before running:
- ✓ Double-check drive names
- ✓ Verify drives are not mounted
- ✓ Ensure no critical data remains
- ✓ Confirm other systems aren't using the drives
- ✓ Type "ERASE" carefully when prompted

---

Ready to start? Run:
```bash
sudo ./hdd-test.sh --help
```


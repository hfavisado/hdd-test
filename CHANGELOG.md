# Changelog - Version 2.1 (2026-11-30)

## Graceful Interruption

- `Ctrl-C` (SIGINT), SIGTERM, and SIGHUP now stop badblocks cleanly instead of
  killing the worker without results
- Partial badblocks output is flushed and retained for every drive
- `session.log` receives a `TEST TERMINATED` section and `session.info` records
  the termination signal and time
- A `termination.txt` file is added to the archive when the session is
  interrupted
- Per-drive output now includes a `Result: PASS|FAIL|TERMINATED` line
- The archive is still created after interruption, and the worker exits with
  status `130`
- Added `tests/termination.sh` to verify interruption, markers, and archive
  contents

# Changelog - Version 2.0 (2026-11-20)

Historical note: multi-drive testing now runs in parallel; see README.md for current behavior.

## Summary of Changes

This release significantly simplifies the hdd-test script, focusing on core badblocks testing functionality with real-time output display and proper timing information.

## Removed Features

- **SMART Data Collection**: Removed all smartctl operations (before/after SMART analysis, SMART attribute comparison)
- **Temperature Monitoring**: Removed per-drive temperature monitoring with critical/warning thresholds
- **Complex Result Evaluation**: Removed sophisticated multi-factor result classification (PASS/FAIL/INCOMPLETE/ERROR)
- **Parallel Drive Testing**: Changed from concurrent testing of multiple drives to sequential testing
- **Summary Generation**: Removed the complex summary.txt file generation

## New/Improved Features

- **Real-Time Output Display**: Badblocks output is now displayed directly in the tmux terminal as it runs
- **Cleaner Logging**: Simplified logging structure in `/run/hdd-test/`
- **Timing Information**: Start time, end time, and exit codes are clearly displayed
- **Sequential Testing**: Drives are tested one after another, making output easier to follow
- **Simpler Archive**: Straightforward tar.gz archive with start-time-based filename
- **Reduced Dependencies**: No longer requires `smartctl` or `stat`

## File Structure Changes

### Previous Structure
```
/run/hdd-test/
├── session.info
├── status
├── summary.txt
├── session.log
└── [DRIVE]/
    ├── metadata.txt
    ├── smart-before.txt
    ├── smart-after.txt
    ├── temperature.csv
    ├── badblocks.txt
    └── result.txt
```

### New Structure
```
/run/hdd-test/
├── session.info
├── start-time.txt
├── session.log
├── badblocks-sda.txt
├── badblocks-sdb.txt
└── ...
```

## Archive Naming Changes

- **Previous**: `hdd-test-20261119-203000.tar.gz` (YYYYMMDD-HHMMSS)
- **New**: `hdd-test-2026-11-20-14-30-00.tar.gz` (YYYY-MM-DD-HH-MM-SS)

This change uses the ISO 8601 date format and maintains consistency across filenames and log timestamps.

## Command-Line Changes

### Removed Options
- `--results` - No longer needed; results are displayed in real-time
- `--export PATH` - Archive is created automatically
- `--temp-warn TEMP` - Temperature monitoring removed
- `--temp-abort TEMP` - Temperature monitoring removed

### New Option Behavior
- `--output PATH` - Now accepts both directory and file paths (auto-detects)

## Usage Examples

### Before (v1.0)
```bash
# Check status after starting
sudo ./hdd-test.sh --status

# View results
sudo ./hdd-test.sh --results

# Export to new location
sudo ./hdd-test.sh --export /mnt/backup/results.tar.gz

# Adjust temperature thresholds
sudo ./hdd-test.sh --temp-warn 50 --temp-abort 55 sda
```

### After (v2.0)
```bash
# Check status after starting
sudo ./hdd-test.sh --status

# View results (attach to live session or extract archive)
sudo ./hdd-test.sh --attach
tar -xzf ~/hdd-test-*.tar.gz

# Archive is automatic; specify destination with --output
sudo ./hdd-test.sh --output /mnt/backup sda

# No temperature options (not applicable to simplified version)
```

## Performance Implications

### Improvements
- **Lower Dependencies**: Faster startup time (no smartctl checks)
- **Simpler Logic**: Fewer calculations and comparisons during testing
- **Less I/O**: No periodic SMART queries or temperature reads
- **Cleaner Output**: Easier to understand and debug

### Trade-offs
- **No Temperature Monitoring**: Cannot detect overheating scenarios
- **No SMART Comparison**: Cannot catch SMART attribute degradation
- **Less Analysis**: Exit code is the main indicator (simpler but less detailed)

## Migration Guide

If you were using v1.0 and want to upgrade:

1. **Stop any running tests**
   ```bash
   sudo ./hdd-test.sh --attach
   # Press Ctrl+C to stop, then upgrade
   ```

2. **Back up old archives**
   ```bash
   cp ~/hdd-test-*.tar.gz ~/hdd-test-backups/
   ```

3. **Replace the script**
   ```bash
   cp hdd-test.sh /usr/local/bin/hdd-test.sh
   ```

4. **No configuration changes needed**
   - Archive destination behavior is compatible
   - Drive validation is the same

## Breaking Changes

- **Exit codes interpretation**: No longer uses PASS/FAIL/INCOMPLETE classifications; relies on badblocks exit code (0 = success, non-zero = error)
- **Archive contents**: Significantly simplified structure
- **Command-line options**: `--results`, `--export`, `--temp-*` options removed

## Rationale

The simplified approach prioritizes:

1. **Reliability**: Less complexity = fewer failure modes
2. **Usability**: Clearer output and simpler operation
3. **Speed**: Faster testing without periodic SMART/temperature checks
4. **Minimal Writes**: Better for SD card systems (fewer I/O operations)
5. **Transparency**: Users can see exactly what badblocks is reporting

## Recommendations

If you need SMART monitoring or temperature tracking:

- Run badblocks independently with this script
- Use separate monitoring tools (e.g., `smartctl` in a separate session)
- Create custom post-processing scripts to analyze archived badblocks output
- Consider this script a lightweight alternative for basic HDD validation

---

**Version**: 2.0  
**Release Date**: 2026-11-20  
**Previous Version**: 1.0

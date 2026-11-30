# Example Results

This directory contains example output files that demonstrate what the test results look like.

## Directory Structure

```
examples/
├── successful-test/           # Example of successful test
│   ├── session.info
│   ├── summary.txt
│   └── sda/
│       ├── metadata.txt
│       ├── smart-before.txt
│       ├── smart-after.txt
│       ├── temperature.csv
│       ├── badblocks.txt
│       └── result.txt
├── multi-drive-test/          # Example of multiple drives
│   ├── summary.txt
│   ├── sda/
│   ├── sdb/
│   └── sdc/
├── failed-drive-test/         # Example with errors detected
└── incomplete-test/           # Example with temperature abort
```

## Example Files

### Session Info
Shows when the test started, which drives were tested, and final archive location.

### Summary
Overall test results for all drives tested in one session.

### Drive Metadata
Drive identification (model, serial, capacity) and test timing.

### SMART Data Files
Before and after SMART attributes for detailed analysis.

### Temperature CSV
Time-series temperature data with status (NORMAL, WARNING, CRITICAL).

### Badblocks Output
Raw badblocks test output showing progress and any errors detected.

### Result Classification
Final result for each drive (PASS/FAIL/INCOMPLETE/ERROR) with reason.

## Interpreting Results

### PASS Result
```
Drive: /dev/sda
Status: PASS
Reason: No issues detected
```
- All badblocks tests completed successfully
- No new SMART errors detected
- Temperature remained within normal limits
- Drive is healthy and can be deployed

### FAIL Result (Bad Sectors)
```
Drive: /dev/sda
Status: FAIL
Reason: Badblocks detected read/write errors (exit code: 1)
```
- Badblocks found defective sectors
- Drive has hardware errors
- Drive should be returned to manufacturer
- Do not use in production

### FAIL Result (SMART Change)
```
Drive: /dev/sda
Status: FAIL
Reason: SMART attribute Reallocated_Sector_Ct increased
```
- Drive is performing sector reallocation
- Indicates early drive failure signs
- Drive may need replacement soon
- Use for non-critical data only

### INCOMPLETE Result (Temperature)
```
Drive: /dev/sda
Status: INCOMPLETE
Reason: Test aborted due to critical temperature
```
- Temperature exceeded abort threshold (default: 50°C)
- Drive got too hot during testing
- Could indicate cooling issue
- Retest with better cooling conditions

### TERMINATED Result (Manual Interruption)
```
Drive: /dev/sda
Status: TERMINATED
Reason: Badblocks was interrupted by SIGINT
```
- Test was manually stopped with `Ctrl-C` or received SIGTERM/SIGHUP
- Partial logs and `termination.txt` are still archived
- Retest to completion for full validation
- Drive status is unknown until full test completes

### ERROR Result
```
Drive: /dev/sda
Status: ERROR
Reason: Badblocks did not complete
```
- Testing infrastructure issue
- Check system logs for more details
- Retest on different system if possible

## Temperature Analysis

Normal progression (Healthy Drive):
```
timestamp,temperature_c,status
2026-11-19 12:00:00,35,INITIAL
2026-11-19 12:01:00,38,NORMAL
2026-11-19 12:02:00,40,NORMAL
2026-11-19 12:03:00,42,NORMAL
2026-11-19 12:04:00,43,NORMAL
2026-11-19 12:05:00,43,NORMAL
```

Warning condition (Temperature Rising):
```
2026-11-19 14:00:00,44,NORMAL
2026-11-19 14:01:00,45,WARNING
2026-11-19 14:02:00,46,WARNING
2026-11-19 14:03:00,48,WARNING
2026-11-19 14:04:00,50,CRITICAL    <- Test aborted here
```

## Analyzing Badblocks Output

### Successful Output
```
Checking blocks 0 to 123456789
Checking for bad blocks (destructive read-write test)
Testing with pattern 0xaa: done
Reading and comparing: 123456789/123456789, 0:30:45 elapsed
pass 1/4
...
pass 4/4
Rebooting... [Press 'y' to continue]

0 bad blocks found.
```

### Output with Errors
```
...
pass 1/4
Testing with pattern 0xaa: done
Reading and comparing: 50123456/123456789, 0:15:30 elapsed. Last block: 50123456
read error at offset 50123456
...
pass completed
Rebooting... [Press 'y' to continue]

X bad blocks found.
```

## SMART Attribute Interpretation

### Healthy Drive (Before)
```
  5 Reallocated_Sector_Ct        0x0033   100   100   036    Pre-fail  Always       -       0
 10 Spin_Retry_Count              0x0013   100   100   097    Pre-fail  Always       -       0
184 End-to-End_Error              0x0032   100   100   099    Old_age   Always       -       0
187 Reported_Uncorrect            0x0032   100   100   000    Old_age   Always       -       0
188 Command_Timeout               0x0032   100   100   000    Old_age   Always       -       0
197 Current_Pending_Sector        0x0012   100   100   000    Old_age   Always       -       0
198 Offline_Uncorrectable         0x0010   100   100   000    Old_age   Offline      -       0
199 UDMA_CRC_Error_Count          0x003e   200   200   000    Old_age   Always       -       0
```

### Drive With Issues (After)
```
  5 Reallocated_Sector_Ct        0x0033    85    85   036    Pre-fail  Always       -     128   <- INCREASED!
 10 Spin_Retry_Count              0x0013   100   100   097    Pre-fail  Always       -       5   <- INCREASED!
...
197 Current_Pending_Sector        0x0012    90    90   000    Old_age   Always       -      12   <- INCREASED!
198 Offline_Uncorrectable         0x0010    88    88   000    Old_age   Offline      -      25   <- INCREASED!
```

Concerning attributes to watch:
- **Reallocated_Sector_Ct**: Should NOT increase (indicates bad sectors)
- **Current_Pending_Sector**: Should NOT increase (sectors pending reallocation)
- **Offline_Uncorrectable**: Should NOT increase (uncorrectable read errors)
- **UDMA_CRC_Error_Count**: Should NOT increase (communication errors)

## Multi-Drive Test Example

When testing multiple drives simultaneously:

```
Drive: /dev/sda
Status: PASS
Reason: No issues detected
Timestamp: 2026-11-19 20:35:00

Drive: /dev/sdb
Status: FAIL
Reason: Badblocks detected read/write errors (exit code: 1)
Timestamp: 2026-11-19 20:40:00

Drive: /dev/sdc
Status: PASS
Reason: No issues detected
Timestamp: 2026-11-19 20:38:00
```

Each drive:
- Tests independently
- Has its own temperature monitoring
- Completes at its own pace
- Failure of one doesn't stop others

## Extracting and Analyzing Results

```bash
# Extract archive
tar -xzf hdd-test-20261119-203000.tar.gz
cd hdd-test-20261119-203000/

# View results summary
cat summary.txt

# Check specific drive
cat sda/result.txt
cat sda/metadata.txt

# Analyze temperature data
cat sda/temperature.csv

# Count badblocks errors
grep "read error\|write error" sda/badblocks.txt | wc -l

# Compare SMART attributes
diff sda/smart-before.txt sda/smart-after.txt | grep "^<\|^>" | less

# Full drive analysis
cat sda/smart-before.txt sda/smart-after.txt sda/temperature.csv sda/result.txt
```

## Record Keeping

For archival and reference:

1. Store archive in multiple locations
2. Document test date and reason
3. Keep for future reference (minimum 1 year)
4. Include in drive RMA requests if applicable
5. Track results for fleet health monitoring

---

For more information, see:
- README.md - Full documentation
- QUICKSTART.md - Quick start guide

# HDD Comprehensive Destructive Testing Script - Complete Index

## Quick Navigation

📌 **New to this project?** Start here:
1. Read [QUICKSTART.md](QUICKSTART.md) (5 minutes)
2. Run [hdd-test-precheck.sh](hdd-test-precheck.sh)
3. Execute `sudo ./hdd-test.sh --help`

## Project Files

### Executable Scripts
| File | Purpose | Usage |
|------|---------|-------|
| [hdd-test.sh](hdd-test.sh) | Main testing script | `sudo ./hdd-test.sh [OPTIONS] DRIVES` |
| [hdd-test-precheck.sh](hdd-test-precheck.sh) | System validation helper | `bash hdd-test-precheck.sh` |

### Documentation

| Document | Purpose | Audience | Read Time |
|----------|---------|----------|-----------|
| [QUICKSTART.md](QUICKSTART.md) | 5-minute setup guide | Everyone | 5 min |
| [README.md](README.md) | Complete feature reference | Users & Operators | 20 min |
| [TECHNICAL.md](TECHNICAL.md) | Architecture & internals | Developers & Admins | 30 min |
| [EXAMPLES.md](EXAMPLES.md) | Result interpretation | Users & Analysts | 15 min |
| [MANIFEST.md](MANIFEST.md) | Project contents checklist | Deployment | 10 min |
| [IMPLEMENTATION_SUMMARY.md](IMPLEMENTATION_SUMMARY.md) | Completion status | Project Managers | 10 min |
| [INDEX.md](INDEX.md) | This file | Everyone | 5 min |

## Feature Quick Reference

### Commands
```bash
# Start testing
sudo ./hdd-test.sh sda                    # Single drive
sudo ./hdd-test.sh sda sdb sdc            # Multiple drives
sudo ./hdd-test.sh --output /path sda     # Custom archive location

# Monitor
sudo ./hdd-test.sh --status               # Check running test
sudo ./hdd-test.sh --attach               # View live session
sudo ./hdd-test.sh --results              # View completed results
sudo ./hdd-test.sh --help                 # Display help
```

### Key Features
- ✅ Destructive four-pattern badblocks testing
- ✅ Simultaneous multi-drive testing
- ✅ Per-drive temperature monitoring
- ✅ SMART analysis (before/after)
- ✅ Comprehensive validation
- ✅ RAM-based logging
- ✅ Automatic archiving
- ✅ tmux integration for detached execution

### Safety Features
- ✅ Root privilege requirement
- ✅ Dependency verification
- ✅ System disk protection
- ✅ RAID/LVM/ZFS detection
- ✅ Explicit "ERASE" confirmation
- ✅ Concurrent execution prevention
- ✅ File overwrite protection

## Installation

### For Linux Systems

**Debian/Ubuntu:**
```bash
sudo apt-get install smartmontools badblocks tmux
cp hdd-test.sh /usr/local/bin/
chmod +x /usr/local/bin/hdd-test.sh
```

**RHEL/CentOS:**
```bash
sudo yum install smartmontools badblocks tmux
cp hdd-test.sh /usr/local/bin/
chmod +x /usr/local/bin/hdd-test.sh
```

**Alpine Linux:**
```bash
sudo apk add smartmontools badblocks tmux
cp hdd-test.sh /usr/local/bin/
chmod +x /usr/local/bin/hdd-test.sh
```

**Verification:**
```bash
bash hdd-test-precheck.sh
```

## Workflow Examples

### Example 1: Test Single Drive
```bash
# 1. Check if system is ready
bash hdd-test-precheck.sh

# 2. Start test
sudo ./hdd-test.sh sda

# 3. When prompted, type: ERASE

# 4. Script detaches, you can disconnect SSH

# 5. Later, check status
sudo ./hdd-test.sh --status

# 6. View results
sudo ./hdd-test.sh --results

# 7. Archive is in home directory
ls -lh ~/hdd-test-*.tar.gz
```

### Example 2: Test Multiple Drives
```bash
# Start with 3 drives
sudo ./hdd-test.sh sda sdb sdc

# Type: ERASE

# Monitor each drive independently
sudo ./hdd-test.sh --attach

# Results for all drives in one archive
tar -xzf ~/hdd-test-*.tar.gz
ls hdd-test-*/  # Shows sda/ sdb/ sdc/
```

### Example 3: Custom Archive Location
```bash
# Test with network backup destination
sudo ./hdd-test.sh --output /mnt/nas/backups/hdd-test.tar.gz sda

# After completion, archive is at:
ls -lh /mnt/nas/backups/hdd-test.tar.gz
```

## Result Interpretation

| Status | Meaning | Action |
|--------|---------|--------|
| **PASS** | Drive healthy | Safe to deploy |
| **FAIL** | Errors detected | Replace drive |
| **INCOMPLETE** | Test aborted (e.g., overheating) | Retest or investigate |
| **ERROR** | Infrastructure issue | Check logs and retry |

For detailed interpretation, see [EXAMPLES.md](EXAMPLES.md)

## Expected Timeline

| Drive Size | Duration | Notes |
|-----------|----------|-------|
| < 1 TB | 4-8 hours | Small/fast drives |
| 1-4 TB | 8-24 hours | Typical enterprise drives |
| 4-8 TB | 24-48 hours | Large capacity drives |
| > 8 TB | 48-72 hours | Very large drives |

**Note**: Exact timing depends on drive speed, interface, and system load.

## Troubleshooting

| Issue | Solution |
|-------|----------|
| "Must be run as root" | Use `sudo` prefix |
| "Missing dependencies" | Run `bash hdd-test-precheck.sh` for instructions |
| "Drive is mounted" | Unmount with `sudo umount /dev/sda*` |
| "Test already running" | Use `sudo ./hdd-test.sh --attach` to view |
| "No test results" | Use `sudo ./hdd-test.sh --status` to check progress |

For more help, see [README.md - Troubleshooting](README.md#troubleshooting)

## Project Statistics

```
📊 Project Metrics:
   • Total Files: 7
   • Core Script: 841 lines (24 KB)
   • Helper Script: 150+ lines (3.9 KB)
   • Documentation: ~50 KB (6 files)
   • Functions: 30+
   • Safety Checks: 11+
   • Result Types: 4
```

## Support & Resources

### Quick Help
- `sudo ./hdd-test.sh --help` - In-script help
- `bash hdd-test-precheck.sh` - System validation

### Documentation
1. **New Users**: Start with [QUICKSTART.md](QUICKSTART.md)
2. **Full Reference**: Read [README.md](README.md)
3. **Technical Details**: See [TECHNICAL.md](TECHNICAL.md)
4. **Examples**: Review [EXAMPLES.md](EXAMPLES.md)
5. **Components**: Check [MANIFEST.md](MANIFEST.md)

### Common Tasks

**Check if ready to test:**
```bash
bash hdd-test-precheck.sh
```

**Start a test:**
```bash
sudo ./hdd-test.sh sda
```

**Monitor running test:**
```bash
sudo ./hdd-test.sh --status
```

**Reconnect to running test:**
```bash
sudo ./hdd-test.sh --attach
```

**View completed results:**
```bash
sudo ./hdd-test.sh --results
```

**Extract full archive:**
```bash
tar -xzf ~/hdd-test-*.tar.gz
cd hdd-test-*/
ls -la sda/      # View drive-specific results
```

## Development & Deployment

### Pre-Deployment Checklist
- [ ] Run `bash hdd-test-precheck.sh` on target system
- [ ] Verify all dependencies installed
- [ ] Read [QUICKSTART.md](QUICKSTART.md)
- [ ] Test on non-critical drive first
- [ ] Review [TECHNICAL.md](TECHNICAL.md) for architecture
- [ ] Verify system disk protection works
- [ ] Test multi-drive testing (2-3 drives)

### Version Information
- **Version**: 1.0
- **Release Date**: 2026-11-20
- **Status**: Production Ready
- **License**: Provided as-is

## Important Warnings

⚠️ **DESTRUCTIVE TESTING**
- This script **ERASES ALL DATA** on specified drives
- **NO DATA RECOVERY** is possible
- Always verify correct drive names
- Never test the system/boot disk
- Ensure drives are not mounted

## Related Documentation Files

```
hdd-test/
├── hdd-test.sh                    # Main script
├── hdd-test-precheck.sh           # Validation helper
├── INDEX.md                       # This file (navigation)
├── QUICKSTART.md                  # Quick 5-minute guide
├── README.md                      # Complete documentation
├── TECHNICAL.md                   # Architecture guide
├── EXAMPLES.md                    # Output interpretation
├── MANIFEST.md                    # Contents checklist
└── IMPLEMENTATION_SUMMARY.md      # Completion status
```

## License & Usage

This script is provided as-is for comprehensive hard disk testing and validation.

---

**Last Updated**: 2026-11-20  
**Current Version**: 1.0  
**Status**: ✅ Production Ready

**Start here**: [QUICKSTART.md](QUICKSTART.md)

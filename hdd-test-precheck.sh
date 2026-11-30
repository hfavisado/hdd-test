#!/bin/bash

# hdd-test-precheck.sh - Pre-flight validation helper
# This script helps verify your system is ready for HDD testing

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo "=========================================="
echo "HDD Test Pre-Flight Checklist"
echo "=========================================="
echo ""

# Color codes
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

pass() { echo -e "${GREEN}✓${NC} $*"; }
warn() { echo -e "${YELLOW}⚠${NC} $*"; }
fail() { echo -e "${RED}✗${NC} $*"; }

# Check root
echo "Checking root privileges..."
if [[ $EUID -eq 0 ]]; then
    pass "Running as root"
else
    warn "Not running as root (re-run with sudo for full check)"
fi
echo ""

# Check dependencies
echo "Checking dependencies..."
DEPS=(badblocks smartctl tmux tar lsblk findmnt flock stat df)
MISSING=()

for cmd in "${DEPS[@]}"; do
    if command -v "$cmd" &>/dev/null; then
        pass "$cmd installed"
    else
        fail "$cmd NOT FOUND"
        MISSING+=("$cmd")
    fi
done

if [[ ${#MISSING[@]} -gt 0 ]]; then
    echo ""
    fail "Missing dependencies: ${MISSING[*]}"
    echo "Install with:"
    echo "  sudo apt-get install smartmontools badblocks tmux  # Debian/Ubuntu"
    echo "  sudo yum install smartmontools badblocks tmux      # RHEL/CentOS"
    exit 1
fi
echo ""

# Check /run is tmpfs
echo "Checking /run is tmpfs..."
if mount | grep -q "on /run.*type tmpfs\|on /run.*type ramfs"; then
    pass "/run is tmpfs"
else
    warn "/run may not be tmpfs (continuing anyway)"
fi
echo ""

# Check /run space
echo "Checking /run available space..."
AVAILABLE=$(df /run | awk 'NR==2 {print $4}')
if [[ $AVAILABLE -gt 10240 ]]; then
    pass "/run has sufficient space (${AVAILABLE}KB available)"
else
    fail "/run has insufficient space (${AVAILABLE}KB available, need 10MB)"
    exit 1
fi
echo ""

# List drives
echo "Available block devices:"
if command -v lsblk &>/dev/null; then
    lsblk -d -o NAME,SIZE,MODEL
else
    ls -la /dev/sd? /dev/nvme?n? 2>/dev/null || true
fi
echo ""

# Check for mounted drives
echo "Checking for mounted drives..."
MOUNTED=$(mount | grep -E "^/dev/(sd|nvme)" | awk '{print $1}' | sed 's|/dev/||' | sed 's/[0-9]*$//' | sort -u || true)
if [[ -n "$MOUNTED" ]]; then
    warn "Mounted drives (must be unmounted before testing):"
    echo "$MOUNTED" | while read -r drive; do
        echo "  - $drive"
    done
else
    pass "No mounted drives detected"
fi
echo ""

# System disk check
echo "Identifying system disk..."
SYSTEM_DISK=$(lsblk -n -d -o NAME $(findmnt -n -o SOURCE /) 2>/dev/null | head -1 || echo "unknown")
if [[ -n "$SYSTEM_DISK" ]]; then
    warn "System disk: $SYSTEM_DISK (DO NOT TEST THIS DRIVE!)"
else
    warn "Could not identify system disk"
fi
echo ""

# Active swap check
echo "Checking for active swap..."
if [[ -f /proc/swaps ]]; then
    SWAP_DRIVES=$(grep -E "^/dev/(sd|nvme)" /proc/swaps 2>/dev/null || true)
    if [[ -n "$SWAP_DRIVES" ]]; then
        warn "Active swap devices:"
        echo "$SWAP_DRIVES" | awk '{print "  - " $1}'
    else
        pass "No swap on block devices"
    fi
else
    pass "No swap detected"
fi
echo ""

# Check SMART support
echo "Checking SMART support..."
DRIVES=$(lsblk -d -n -o NAME | head -5 || true)
if [[ -n "$DRIVES" ]]; then
    for drive in $DRIVES; do
        if smartctl -i "/dev/$drive" &>/dev/null 2>&1; then
            pass "/dev/$drive supports SMART"
        else
            warn "/dev/$drive SMART status unclear"
        fi
    done
else
    warn "No drives found to test SMART support"
fi
echo ""

# Summary
echo "=========================================="
echo "Pre-Flight Check Complete"
echo "=========================================="
echo ""
echo "If all checks passed, you can start testing with:"
echo "  sudo ./hdd-test.sh sda"
echo ""
echo "For more information:"
echo "  sudo ./hdd-test.sh --help"
echo "  cat QUICKSTART.md"
echo "  cat README.md"

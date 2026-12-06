#!/bin/sh
# Fake reinstall.sh — ONLY for testing install-dd.sh.
# Used via DD_REINSTALL_SH to substitute the embedded reinstall script.
# Contains the markers the wrapper verifies, then echoes its args and exits 0.
# Never performs a reinstall.
# SCRIPT_VERSION=FAKE-TEST-1
# verify_os_name
echo "FAKE-UPSTREAM ARGS: $*"
exit 0

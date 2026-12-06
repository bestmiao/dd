#!/bin/sh
# Fake upstream reinstall.sh — ONLY for testing the dd wrapper.
# Contains the markers the wrapper verifies, then echoes its args and exits 0.
# Never performs a reinstall.
# SCRIPT_VERSION=FAKE-TEST-1
# verify_os_name
echo "FAKE-UPSTREAM ARGS: $*"
exit 0

#!/usr/bin/env bash
# Unified compatibility wrapper -> adb-connect-all
exec "${ADB_CONNECT_ALL_TOOL:-${HOME}/.local/bin/adb-connect-all}" "$@"

#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
if [ $# -eq 0 ]; then
    exec python3 "$SCRIPT_DIR/flash.py" "$SCRIPT_DIR"
else
    exec python3 "$SCRIPT_DIR/flash.py" "$@"
fi

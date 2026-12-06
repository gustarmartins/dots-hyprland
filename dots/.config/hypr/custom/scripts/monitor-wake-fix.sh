#!/usr/bin/env bash
set -euo pipefail
# Use the shared, verified profile without disabling the output or moving its
# workspaces. Optionally pass an output name (default: all active outputs).
exec "$HOME/.local/bin/refresh-displays" cycle "${1:-}"

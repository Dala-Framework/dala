#!/usr/bin/env bash
# Compatibility wrapper for the packaged setup script.
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
exec bash "$REPO_ROOT/priv/setup/android_setup.sh" "$@"

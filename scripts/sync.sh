#!/usr/bin/env bash
# Install or update dependencies: a passthrough to `uv sync`.
#
#   ./scripts/sync.sh
#   ./scripts/sync.sh --dry-run
#
# It exists because a bare `uv sync` in a clean shell dies partway through the NVIDIA
# downloads: the timeout and mirror settings in scripts/env.sh are required.
set -euo pipefail
script_dir="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
cd "$script_dir/.."
. "$script_dir/env.sh"
exec uv sync "$@"

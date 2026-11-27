# Environment for this project. Every entry point sources this file; add new ones the
# same way. Nothing here outlives the process tree that sourced it.

# Running this file would export into a shell that exits at once, which looks like it
# worked.
if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  echo "scripts/env.sh is meant to be sourced: . scripts/env.sh" >&2
  exit 1
fi

if ! command -v uv >/dev/null 2>&1; then
  echo "env.sh: uv is not on PATH (install: curl -LsSf https://astral.sh/uv/install.sh | sh)" >&2
  return 1
fi

_env_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# The NVIDIA mirror serves big wheels at a few MB/s; uv's 30 s default aborts the
# install mid-download, and there is no config key for this (unlike link-mode).
export UV_HTTP_TIMEOUT="${UV_HTTP_TIMEOUT:-600}"

. "$_env_dir/git-mirror.sh"
. "$_env_dir/arch-shim.sh"

unset _env_dir

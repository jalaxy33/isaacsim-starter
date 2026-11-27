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

# Isaac Sim bundles ROS 2 Humble for hosts without a system install. It only detects
# Ubuntu, so elsewhere the bridge extension logs "ROS2 Bridge startup failed" and
# disables itself on every editor start. Point it at the bundled libraries instead; a
# ROS_DISTRO from the caller means a real ROS is sourced and wins.
if [ -z "${ROS_DISTRO:-}" ]; then
  for _ros2_lib in "${UV_PROJECT_ENVIRONMENT:-$PWD/.venv}"/lib/python3.*/site-packages/isaacsim/exts/isaacsim.ros2.core/humble/lib; do
    [ -d "$_ros2_lib" ] || continue
    export ROS_DISTRO=humble
    export RMW_IMPLEMENTATION="${RMW_IMPLEMENTATION:-rmw_fastrtps_cpp}"
    case ":$LD_LIBRARY_PATH:" in
      *":$_ros2_lib:"*) ;;
      *) export LD_LIBRARY_PATH="$_ros2_lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" ;;
    esac
    break
  done
  unset _ros2_lib
fi

unset _env_dir

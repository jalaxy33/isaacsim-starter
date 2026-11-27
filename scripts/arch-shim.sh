#!/usr/bin/env bash
# Isaac Sim's asset-converter natives are built for Ubuntu, where libnsl and libxml2
# carry .so.2 sonames that Arch does not ship. The symlinks go to .local/lib and are put
# on the loader path for this process only; the system stays untouched. Only Kit's
# mesh/asset import path loads that extension, never training or simulation.
#
# Not under .venv: this file is sourced before uv creates the environment, and a bare
# .venv/lib makes uv refuse the venv ("not a valid Python environment").
_shim_lib="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/.local/lib"
mkdir -p "$_shim_lib"
_shim_cache="$(ldconfig -p 2>/dev/null || true)"

_shim_present() {
  printf '%s\n' "$_shim_cache" | awk -v lib="$1" '$1 == lib { found = 1 } END { exit !found }'
}

_shim_link() {
  local wanted="$1" provided="$2" source_path
  # Distros that already ship this soname (Ubuntu does) need nothing, and should not
  # be told so on every run.
  _shim_present "$wanted" && return 0
  source_path="$(printf '%s\n' "$_shim_cache" | awk -v lib="$provided" '$1 == lib && !found { print $NF; found = 1 }')"
  if [ -z "$source_path" ]; then
    echo "arch-shim: $provided not found, skipping $wanted" >&2
    return 0
  fi
  [ -e "$_shim_lib/$wanted" ] || ln -s "$source_path" "$_shim_lib/$wanted"
}

_shim_link libnsl.so.2 libnsl.so.1
_shim_link libxml2.so.2 libxml2.so.16

case ":${LD_LIBRARY_PATH:-}:" in
  *":$_shim_lib:"*) ;;
  *) export LD_LIBRARY_PATH="$_shim_lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" ;;
esac

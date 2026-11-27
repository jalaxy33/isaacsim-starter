#!/usr/bin/env bash
# Edge cases for the scripts themselves (check.sh covers the workflow). No installs,
# temp dirs only.
#
#   ./scripts/tests/selftest.sh
set -uo pipefail
test_dir="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
scripts_dir="$test_dir/.."
cd "$scripts_dir/.."
project_dir="$PWD"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
fails=0

ok() { printf 'ok    %s\n' "$*"; }
bad() {
  printf 'FAIL  %s\n' "$*"
  fails=$((fails + 1))
}

out=""
code=0
run() { # run <command...>; captures combined output and the exit status
  out="$("$@" 2>&1)"
  code=$?
}

expect() { # expect <description> <actual> <wanted>
  if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (got '$2', wanted '$3')"; fi
}

contains() { # contains <description> <haystack> <needle>
  case "$2" in
    *"$3"*) ok "$1" ;;
    *) bad "$1 (no '$3' in output)" ;;
  esac
}

# --- git-mirror.sh ----------------------------------------------------------

run env GIT_MIRROR=https://ghfast.top bash -c '. "$1/scripts/git-mirror.sh"; printf %s "$GIT_CONFIG_KEY_0"' \
  _ "$project_dir"
expect "mirror URL without a trailing slash is normalised" \
  "$out" 'url.https://ghfast.top/https://github.com/.insteadOf'

run env GIT_MIRROR= bash -c '. "$1/scripts/git-mirror.sh"; printf %s "${GIT_CONFIG_COUNT-unset}"' _ "$project_dir"
expect "GIT_MIRROR= disables the rewrite" "$out" "unset"

out="$(env GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_0='url.https://example.invalid/.insteadOf' \
  bash -c '. "$1/scripts/git-mirror.sh"; printf "%s %s" "$GIT_CONFIG_COUNT" "$GIT_CONFIG_KEY_0"' \
  _ "$project_dir" 2>"$tmp/foreign.err")"
expect "a user-set GIT_CONFIG_COUNT is left alone" "$out" "2 url.https://example.invalid/.insteadOf"
contains "and that case is explained on stderr" "$(cat "$tmp/foreign.err")" "already set"

# --- env.sh -----------------------------------------------------------------

run bash -c '. "$1/scripts/env.sh"; . "$1/scripts/env.sh"' _ "$project_dir"
expect "sourcing env.sh twice is quiet" "$out" ""

run env UV_HTTP_TIMEOUT=42 bash -c '. "$1/scripts/env.sh"; printf %s "$UV_HTTP_TIMEOUT"' _ "$project_dir"
expect "an explicit UV_HTTP_TIMEOUT is preserved" "$out" "42"

run bash -c 'export PATH=/nonexistent; . "$1/scripts/env.sh"' _ "$project_dir"
contains "a missing uv is reported, not a bare 'command not found'" "$out" "uv is not on PATH"

run bash "$project_dir/scripts/env.sh"
contains "running env.sh directly is refused" "$out" "meant to be sourced"

for fragment in scripts/env.sh scripts/git-mirror.sh scripts/arch-shim.sh; do
  expect "$fragment is not executable" "$(stat -c %a "$fragment")" "644"
done

# On a distro that already ships the sonames (Ubuntu), the shim must do nothing and
# say nothing. Fake ldconfig is the only way to test that without leaving Arch.
mkdir -p "$tmp/fakebin" "$tmp/fake/scripts"
cp scripts/arch-shim.sh "$tmp/fake/scripts/"
cat > "$tmp/fakebin/ldconfig" <<'CACHE'
#!/bin/sh
printf '%s\n' \
  "	libnsl.so.2 (libc6,x86-64) => /lib/x86_64-linux-gnu/libnsl.so.2" \
  "	libxml2.so.2 (libc6,x86-64) => /lib/x86_64-linux-gnu/libxml2.so.2"
CACHE
chmod +x "$tmp/fakebin/ldconfig"
PATH="$tmp/fakebin:$PATH" bash -c '. "$1/arch-shim.sh"' _ "$tmp/fake/scripts" 2>"$tmp/shim.err"
expect "an Ubuntu-like system creates no symlinks" "$(ls -A "$tmp/fake/.local/lib" | wc -l)" "0"
expect "and the shim stays quiet there" "$(wc -c < "$tmp/shim.err")" "0"

# The bundled ROS 2 libs live inside the venv; env.sh must wire them up, and must not
# override a caller that already sourced a real ROS.
mkdir -p "$tmp/ros2/scripts" \
  "$tmp/ros2/.venv/lib/python3.12/site-packages/isaacsim/exts/isaacsim.ros2.core/humble/lib"
cp scripts/env.sh scripts/git-mirror.sh scripts/arch-shim.sh "$tmp/ros2/scripts/"
run bash -c 'cd "$1" && . scripts/env.sh && printf "%s %s" "$ROS_DISTRO" "${LD_LIBRARY_PATH%%:*}"' _ "$tmp/ros2"
expect "the bundled ROS 2 is wired up" "$out" \
  "humble $tmp/ros2/.venv/lib/python3.12/site-packages/isaacsim/exts/isaacsim.ros2.core/humble/lib"
run env ROS_DISTRO=jazzy bash -c 'cd "$1" && . scripts/env.sh && printf %s "$ROS_DISTRO"' _ "$tmp/ros2"
expect "an already-sourced ROS wins" "$out" "jazzy"

# --- entry points -----------------------------------------------------------

run ./run --help
expect "run --help exits 0" "$code" "0"
contains "and lists the flags" "$out" "--empty"

run ./run --sync --dry-run
expect "run --sync forwards to sync.sh" "$code" "0"

run ./scripts/check.sh bogus
expect "an unknown check stage fails" "$code" "1"
contains "and names the stage" "$out" "unknown stage: bogus"

# check cfg is about uv.toml, so the copy leaves it out.
mkdir -p "$tmp/noindex"
cp -r run scripts pyproject.toml uv.lock .python-version "$tmp/noindex/"
run "$tmp/noindex/scripts/check.sh" cfg
expect "check cfg without uv.toml fails" "$code" "1"
contains "and says uv.toml is missing" "$out" "uv.toml is missing"

# The same copy under a path with spaces.
mkdir -p "$tmp/with space"
cp -r run scripts pyproject.toml uv.toml uv.lock .python-version "$tmp/with space/"
run bash -c 'cd "$1" && ./scripts/sync.sh --dry-run' _ "$tmp/with space"
expect "a path with spaces works" "$code" "0"

ln -sf "$project_dir/scripts/sync.sh" "$tmp/sync-link"
run bash -c 'cd / && "$1" --dry-run' _ "$tmp/sync-link"
expect "a symlinked invocation works" "$code" "0"

ln -sf "$project_dir/scripts/check.sh" "$tmp/check-link"
run bash -c 'cd / && "$1" bogus' _ "$tmp/check-link"
expect "a symlinked check.sh works" "$code" "1"

# A failed relock must not leave a half-rewritten lock; UV_OFFLINE makes it fail fast.
lock_sum="$(md5sum uv.lock | cut -d' ' -f1)"
run env UV_OFFLINE=1 ./scripts/check.sh portable
expect "a failing portable relock fails the stage" "$code" "1"
contains "and says the lock was restored" "$out" "was restored"
expect "the original uv.lock is back" "$(md5sum uv.lock | cut -d' ' -f1)" "$lock_sum"
if [ -e uv.lock.mirror ]; then
  bad "the lock backup was left behind"
  rm -f uv.lock.mirror
else
  ok "no lock backup left behind"
fi

echo
if [ "$fails" -eq 0 ]; then
  echo "all edge cases pass"
else
  echo "$fails edge case(s) failed"
  exit 1
fi

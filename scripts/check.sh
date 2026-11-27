#!/usr/bin/env bash
# Check the workflow: each stage asserts one claim about this project.
#
#   ./scripts/check.sh cfg         index routing comes from ./uv.toml, global config untouched  (~1 min, metadata only)
#   ./scripts/check.sh lock        resolution is the intended one and lands in uv.lock          (~1 min, metadata only)
#   ./scripts/check.sh portable    a lock with official URLs can be produced per command        (~1 min, metadata only)
#   ./scripts/check.sh deps        isaacsim comes from the wheel, not from a checkout           (seconds)
#   ./scripts/check.sh git-mirror  git deps go through the mirror, no config file written       (~1 min, small clone)
#   ./scripts/check.sh sim         Kit starts and loads extensions without soname errors        (+.venv ~20 GB, GPU)
#   ./scripts/check.sh all         cfg lock git-mirror deps (sim left out)
#   ./scripts/check.sh status      what is currently installed, changes nothing
set -euo pipefail
script_dir="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
cd "$script_dir/.."

. "$script_dir/env.sh"

GLOBAL_UV_CONFIG="$HOME/.config/uv/uv.toml"

pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*" >&2; exit 1; }
note() { printf '      %s\n' "$*"; }

locked_version() {
  awk -v p="$1" '/^name = / { n = $3 } n == "\"" p "\"" && /^version = / { print $3; exit }' "${2:-uv.lock}" 2>/dev/null | tr -d '"'
}

version_at_least() { printf '%s\n%s\n' "$2" "$1" | sort -V -C; }

has_cu130() { grep -qE '^version = "[0-9.]+\+cu130"$' "$1" 2>/dev/null; }

file_state() {
  if [ -e "$1" ]; then md5sum "$1" | cut -d' ' -f1; else echo none; fi
}

assert_unchanged() { # <label> <path> <state before>
  [ "$(file_state "$2")" = "$3" ] || fail "$1 changed: $2"
  pass "$1 unchanged"
}

probe_dirs=()
cleanup() {
  [ "${#probe_dirs[@]}" -eq 0 ] || rm -rf "${probe_dirs[@]}"
}
trap cleanup EXIT

probe_project() { # <dependency>...  -> path of a throwaway project pinned to python 3.12
  local dir dep
  dir="$(mktemp -d)"
  probe_dirs+=("$dir")
  {
    printf '[project]\nname = "probe"\nversion = "0.0.0"\nrequires-python = ">=3.12,<3.13"\ndependencies = [\n'
    for dep in "$@"; do printf '    "%s",\n' "$dep"; done
    printf ']\n\n[tool.uv]\nindex-strategy = "unsafe-best-match"\n'
  } > "$dir/pyproject.toml"
  printf '%s' "$dir"
}

PORTABLE_LOCK_FLAGS=(
  --default-index https://pypi.org/simple
  --index https://pypi.nvidia.com
)

check_cfg() {
  echo "== index routing is project-local =="
  [ -f uv.toml ] || fail "uv.toml is missing: the index config is the thing under test"
  local global_before tmp with_nvidia=no without_nvidia=no

  global_before="$(file_state "$GLOBAL_UV_CONFIG")"

  # Every package is on PyPI as well, so presence proves nothing; the lock records which
  # registry answered, and that is what changes when ./uv.toml is taken away.
  tmp="$(probe_project 'isaacsim-kernel==6.2.0.0')"
  cp uv.toml "$tmp/"
  ( cd "$tmp" && uv lock >/dev/null 2>&1 ) || note "uv lock failed in the probe project"
  grep -q 'registry = "https://pypi.nvidia.cn' "$tmp/uv.lock" 2>/dev/null && with_nvidia=yes

  mv "$tmp/uv.toml" "$tmp/uv.toml.off"
  ( cd "$tmp" && uv lock --refresh >/dev/null 2>&1 ) || true
  grep -q 'registry = "https://pypi.nvidia.cn' "$tmp/uv.lock" 2>/dev/null && without_nvidia=yes

  note "resolved from pypi.nvidia.cn with ./uv.toml:    $with_nvidia"
  note "resolved from pypi.nvidia.cn without ./uv.toml: $without_nvidia"
  [ "$with_nvidia" = yes ] || fail "with ./uv.toml nothing came from pypi.nvidia.cn"
  [ "$without_nvidia" = no ] || fail "pypi.nvidia.cn was used without ./uv.toml, so the index came from somewhere else"
  pass "project uv.toml supplied the NVIDIA index (the user config alone does not)"

  assert_unchanged "user config ($GLOBAL_UV_CONFIG)" "$GLOBAL_UV_CONFIG" "$global_before"
}

check_lock() {
  echo "== the lock holds the intended resolution =="
  local start=$SECONDS
  uv lock
  note "resolved in $((SECONDS - start))s"

  local isaacsim kernel
  isaacsim="$(locked_version isaacsim)"
  kernel="$(locked_version isaacsim-kernel)"
  note "isaacsim=$isaacsim isaacsim-kernel=$kernel"

  [ "$isaacsim" = "6.2.0.0" ] || fail "isaacsim resolved to $isaacsim, expected 6.2.0.0"
  pass "isaacsim is 6.2.0.0"
  [ "$kernel" = "6.2.0.0" ] || fail "isaacsim-kernel resolved to $kernel, expected 6.2.0.0"
  pass "the extension set matches 6.2.0.0"
  grep -q 'pypi.nvidia.cn' uv.lock || fail "no pypi.nvidia.cn URLs: the NVIDIA index did not come from ./uv.toml"
  pass "NVIDIA packages come from pypi.nvidia.cn"
  if grep -qE '^source = \{ (path|editable)' uv.lock; then
    fail "uv.lock resolves something from a local path"
  fi
  pass "uv.lock resolves everything from an index or a git URL"
}

check_portable() {
  echo "== portable lock, produced per command =="
  [ -f uv.lock ] || uv lock
  cp uv.lock uv.lock.mirror
  if ! uv lock --refresh "${PORTABLE_LOCK_FLAGS[@]}"; then
    mv uv.lock.mirror uv.lock
    fail "the portable relock failed; the mirror-flavored uv.lock was restored"
  fi
  local hits
  hits="$(grep -cE 'mirror.sjtu.edu.cn|mirrors.cloud.tencent.com|pypi.nvidia.cn' uv.lock || true)"
  note "mirror URLs in the portable lock: $hits"
  [ "$hits" = "0" ] || fail "the CLI overrides did not fully replace the indexes; add the missing --index entries"
  pass "CLI overrides produced a lock with official URLs"
  mv uv.lock.mirror uv.lock
  note "restored the mirror-flavored uv.lock"
}

check_deps() {
  echo "== the dependency is the released wheel, not a checkout =="
  if ! uv run --no-sync python -c "import isaacsim" >/dev/null 2>&1; then
    fail "isaacsim is not importable here; run ./run --sync first"
  fi
  uv run --no-sync python - <<'PY'
import importlib.metadata as m
import pathlib

import isaacsim

dist = m.distribution("isaacsim")
print(f"      isaacsim {dist.version} from {dist._path.parent}")
print(f"      isaacsim.__file__ = {pathlib.Path(isaacsim.__file__).parent}")
assert ".venv" in str(dist._path), "isaacsim did not come from the project venv"
PY
  pass "isaacsim installed from the wheel"
}

check_git_mirror() {
  echo "== git dependencies use the mirror, no config written =="
  local gitconfig="$HOME/.gitconfig" projectconfig=.git/config
  [ -z "${GIT_CONFIG_GLOBAL:-}" ] || gitconfig="$GIT_CONFIG_GLOBAL"
  local global_before project_before tmp had_gitconfig=no had_projectconfig=no

  [ ! -e "$gitconfig" ] || { had_gitconfig=yes; global_before="$(file_state "$gitconfig")"; }
  [ ! -e "$projectconfig" ] || { had_projectconfig=yes; project_before="$(file_state "$projectconfig")"; }

  tmp="$(probe_project 'six @ git+https://github.com/benjaminp/six.git')"

  # Negative control. --no-cache forces a real clone, so a warm uv cache cannot fake it.
  if (
    export GIT_CONFIG_COUNT=1
    export GIT_CONFIG_KEY_0='url.https://dead.invalid/.insteadOf'
    export GIT_CONFIG_VALUE_0='https://github.com/'
    cd "$tmp" && uv lock --no-cache >/dev/null 2>&1
  ); then
    fail "uv fetched from github.com despite the injected rewrite"
  fi
  pass "uv's git fetch honours the injected rewrite"

  # Mirrors hiccup; retry once before calling it a failure.
  local log="$tmp/mirror.log" attempt
  for attempt in 1 2; do
    if ( cd "$tmp" && uv lock --no-cache >"$log" 2>&1 ); then
      break
    fi
    [ "$attempt" = 1 ] && sleep 5
  done
  if [ "$attempt" = 2 ] && ! grep -q "Resolved" "$log"; then
    tail -5 "$log" >&2
    fail "the configured mirror (${GIT_MIRROR-https://v4.gh-proxy.org/}) could not fetch from github"
  fi
  pass "mirror ${GIT_MIRROR-https://v4.gh-proxy.org/} serves git dependencies"

  if [ "$had_gitconfig" = yes ]; then
    assert_unchanged "git config ($gitconfig)" "$gitconfig" "$global_before"
  else
    note "no $gitconfig, nothing to compare"
  fi
  if [ "$had_projectconfig" = yes ]; then
    assert_unchanged "this repo's .git/config" "$projectconfig" "$project_before"
  else
    note "this directory is not a git repository, nothing to compare"
  fi
}

check_sim() {
  echo "== Kit starts with the project-local soname shim =="
  local log
  log="$(mktemp)"
  probe_dirs+=("$log")
  if ! timeout 600 ./run python scripts/app.py --headless --steps 30 2>&1 | tee "$log"; then
    tail -5 "$log" >&2
    fail "the Kit smoke test did not finish, see $log"
  fi
  if grep -qE 'libnsl\.so\.2|libxml2\.so\.2' "$log"; then
    fail "soname errors still present, see $log"
  fi
  pass "no libnsl.so.2 / libxml2.so.2 failures"
  grep -q 'app: ok' "$log" || fail "the app did not reach the end of its run, see $log"
  pass "the app started, stepped and shut down"
  note "log: $log"
}

check_status() {
  echo "== installed state =="
  uv pip list 2>/dev/null | grep -Ei '^(isaacsim|isaacsim-kernel|warp-lang) ' || note "nothing matched (venv empty or not synced)"
  ls -l .local/lib 2>/dev/null || note ".local/lib not created yet (run creates it)"
}

case "${1:-all}" in
  cfg) check_cfg ;;
  lock) check_lock ;;
  portable) check_portable ;;
  deps) check_deps ;;
  git-mirror) check_git_mirror ;;
  sim) check_sim ;;
  status) check_status ;;
  all)
    check_cfg
    check_lock
    check_git_mirror
    check_deps
    note "sim stage left out of 'all': it needs a GPU"
    ;;
  *) fail "unknown stage: $1" ;;
esac

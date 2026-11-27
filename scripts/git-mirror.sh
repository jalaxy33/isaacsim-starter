# Route git dependencies through a GitHub mirror, for this process tree only.
#
# git's environment-based config injection: no file is written, so ~/.gitconfig, the
# system config and this repo's .git/config stay as they are, and an interactive
# `git push` / `git pull` keeps talking to github.com directly.
#
#   GIT_MIRROR=https://ghfast.top/ ./run ...   # another mirror
#   GIT_MIRROR= ./run ...                      # plain github
#
# Verified against github.com/newton-physics/newton.git: v4.gh-proxy.org,
# gh-proxy.com, ghfast.top.

_git_mirror="${GIT_MIRROR-https://v4.gh-proxy.org/}"
if [ -z "$_git_mirror" ]; then
  return 0
fi
# url.<base>.insteadOf needs exactly one trailing slash here: without it git builds
# "https://ghfast.tophttps://github.com/", which matches nothing and fails silently.
_git_mirror="${_git_mirror%/}/"
_git_key="url.${_git_mirror}https://github.com/.insteadOf"

# Sourced by every entry point, so landing here twice must be quiet.
if [ "${GIT_CONFIG_KEY_0-}" = "$_git_key" ] && [ "${GIT_CONFIG_VALUE_0-}" = "https://github.com/" ]; then
  return 0
fi

if [ -n "${GIT_CONFIG_COUNT:-}" ]; then
  echo "git-mirror: GIT_CONFIG_COUNT is already set by your environment, leaving git config alone" >&2
  return 0
fi

export GIT_CONFIG_COUNT=1
export GIT_CONFIG_KEY_0="$_git_key"
export GIT_CONFIG_VALUE_0="https://github.com/"

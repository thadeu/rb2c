#!/bin/sh
# rb2c on a Mac. The files that rb2c makes are for Linux, so it runs in Docker, with the Ruby of an image.
#
# Environment:
#   RB2C_ARCH   arm64 or amd64: the machine that will run the file (default: as this Mac)
#   RB2C_RUBY   the version of Ruby, 4.0 or newer (default: the one in .ruby-version, or 4.1)
#   RB2C_IMAGE  an image that has your Ruby, your gems and their libraries, instead of ruby:RB2C_RUBY

set -eu

VERSION="@VERSION@"

fail() {
  printf 'rb2c: %s\n' "$*" >&2
  exit 1
}

# The folder of this file, also when the command is a link to it.
here() {
  file="$0"

  while [ -L "$file" ]; do
    link=$(readlink "$file")

    case "$link" in
      /*) file="$link" ;;
      *) file="$(dirname "$file")/$link" ;;
    esac
  done

  cd -P "$(dirname "$file")" && pwd
}

# Docker gets the current folder and nothing else. A file outside of it would be written in the container, and lost.
check_paths() {
  case "$PWD" in
    / | "$HOME") fail "go to the folder of the app first. Docker would get all of $PWD" ;;
  esac

  for one in "$@"; do
    case "$one" in
      "$PWD" | "$PWD"/*) ;;
      /* | .. | ../* | */../* | */..) fail "$one is outside of this folder, and Docker only gets $PWD" ;;
    esac
  done
}

case "${1:-}" in
  version | --version | -v)
    echo "$VERSION"
    exit
    ;;
esac

ROOT=$(here)
ARCH="${RB2C_ARCH:-$(uname -m)}"

case "$ARCH" in
  arm64 | aarch64) ARCH=arm64 ;;
  amd64 | x86_64) ARCH=amd64 ;;
  *) fail "RB2C_ARCH is arm64 or amd64, and not $ARCH" ;;
esac

if [ -z "${RB2C_RUBY:-}" ] && [ -f .ruby-version ]; then
  RB2C_RUBY=$(sed -n 's/^\(ruby-\)\{0,1\}\([0-9][0-9.]*\)[[:space:]]*$/\2/p' .ruby-version | head -n 1)
fi

RUBY="${RB2C_RUBY:-4.1}"

check_paths "$@"
command -v docker >/dev/null 2>&1 || fail "it needs Docker on a Mac: https://docs.docker.com/desktop"
docker info >/dev/null 2>&1 || fail "Docker is not running"

# The gems of the Mac are not for Linux, so the ones of a Gemfile are installed once in a volume of Docker.
# shellcheck disable=SC2016
INSIDE='
  if [ "${1:-}" = build ] || [ "${1:-}" = audit ]; then
    app=. value=

    # The first one that is not an option, or the value of an option. With none, it is this folder
    for one in "$@"; do
      if [ -n "$value" ]; then value=; continue; fi

      case "$one" in
        build | audit | --*=* | --static | --fix) ;;
        --*) value=1 ;;
        *) app="$one"; break ;;
      esac
    done

    [ -f "$app" ] && app=$(dirname "$app")

    if [ -f "$app/Gemfile" ]; then
      (cd "$app" && { bundle check >/dev/null 2>&1 || bundle install; }) || exit 1
    fi
  fi

  exec rb2c "$@"
'

IMAGE="${RB2C_IMAGE:-ruby:$RUBY}"
COLUMNS="${COLUMNS:-$(tput cols 2>/dev/null || echo 120)}"
VOLUMES="-v rb2c-cache-$ARCH:/root/.cache"

# An image of yours has its gems in its own place. A gem in C is only for one version of Ruby.
[ -n "${RB2C_IMAGE:-}" ] || VOLUMES="$VOLUMES -v rb2c-gems-$RUBY-$ARCH:/usr/local/bundle"

# shellcheck disable=SC2086
exec docker run --rm --init --platform "linux/$ARCH" $VOLUMES \
  -v "$PWD:$PWD" -w "$PWD" -v "$ROOT/linux-$ARCH/rb2c:/usr/local/bin/rb2c:ro" \
  -e RB2C_HOME="$HOME" -e COLUMNS="$COLUMNS" -e BUNDLE_FROZEN=true -e BUNDLE_WITHOUT="${BUNDLE_WITHOUT-development:test}" \
  --entrypoint sh "$IMAGE" -c "$INSIDE" rb2c "$@"

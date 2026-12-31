#!/bin/sh
# rb2c installer, for Linux and for a Mac.
#
#   curl -fsSL https://raw.githubusercontent.com/thadeu/rb2c/main/install.sh | sh
#
# Puts the rb2c of the GitHub release in place, after a check of its sha256.
# On a Mac, rb2c runs in Docker, because the files that it makes are for Linux.
#
# Environment:
#   RB2C_VERSION      version to install, with or without "v" (default: latest)
#   RB2C_INSTALL_DIR  where to put the command
#                     (default: /usr/local/bin when writable, else ~/.local/bin)
#   RB2C_URL          where the files of the release are, for a mirror

set -eu

REPO="thadeu/rb2c"
CHECKSUMS=checksums.txt
TMP=""

if [ -t 1 ]; then
  RED=$(printf '\033[0;31m')
  GREEN=$(printf '\033[0;32m')
  YELLOW=$(printf '\033[1;33m')
  CYAN=$(printf '\033[0;36m')
  NC=$(printf '\033[0m')
else
  RED="" GREEN="" YELLOW="" CYAN="" NC=""
fi

log()  { printf '%s[rb2c/install]%s %s\n' "$CYAN" "$NC" "$*"; }
ok()   { printf '%s[rb2c/install]%s %s\n' "$GREEN" "$NC" "$*"; }
warn() { printf '%s[rb2c/install]%s %s\n' "$YELLOW" "$NC" "$*" >&2; }
fail() { printf '%s[rb2c/install]%s %s\n' "$RED" "$NC" "$*" >&2; exit 1; }

cleanup() {
  if [ -n "$TMP" ]; then
    rm -rf "$TMP"
  fi
}

need() {
  command -v "$1" >/dev/null 2>&1 || fail "missing command: $1"
}

detect_platform() {
  case "$(uname -m)" in
    x86_64|amd64)  ARCH=amd64 ;;
    arm64|aarch64) ARCH=arm64 ;;
    *) fail "unsupported architecture: $(uname -m) (rb2c has amd64 and arm64 builds)" ;;
  esac

  case "$(uname -s)" in
    Linux)  PLATFORM="linux-$ARCH" ;;
    Darwin) PLATFORM=darwin ;;
    *) fail "unsupported system: $(uname -s) (rb2c is for Linux, and for a Mac with Docker)" ;;
  esac
}

resolve_tag() {
  if [ -n "${RB2C_VERSION:-}" ]; then
    TAG="v${RB2C_VERSION#v}"

    return
  fi

  log "looking for the latest release"

  TAG=$(curl -fsSL "https://api.github.com/repos/$REPO/releases/latest" |
    sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1)

  if [ -z "$TAG" ]; then
    fail "could not find the latest release; set RB2C_VERSION, for example RB2C_VERSION=0.1.0"
  fi
}

sha256_of() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | cut -d ' ' -f 1
  elif command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$1" | cut -d ' ' -f 1
  else
    fail "need sha256sum or shasum to check the download"
  fi
}

download_and_verify() {
  NAME="rb2c-$TAG-$PLATFORM"
  BASE="${RB2C_URL:-https://github.com/$REPO/releases/download/$TAG}"

  log "downloading $NAME.tar.gz"

  curl -fsSL -o "$TMP/$NAME.tar.gz" "$BASE/$NAME.tar.gz" ||
    fail "download failed: $BASE/$NAME.tar.gz (is there a $TAG?)"

  curl -fsSL -o "$TMP/$CHECKSUMS" "$BASE/$CHECKSUMS" ||
    fail "download failed: $BASE/$CHECKSUMS"

  WANT=$(awk -v f="$NAME.tar.gz" '$2 == f { print $1 }' "$TMP/$CHECKSUMS")

  if [ -z "$WANT" ]; then
    fail "$NAME.tar.gz is not in $CHECKSUMS"
  fi

  GOT=$(sha256_of "$TMP/$NAME.tar.gz")

  if [ "$GOT" != "$WANT" ]; then
    fail "wrong sha256 for $NAME.tar.gz (want $WANT, got $GOT); nothing was installed"
  fi

  tar -xzf "$TMP/$NAME.tar.gz" -C "$TMP" || fail "cannot open $NAME.tar.gz"

  ok "sha256 verified"
}

pick_install_dir() {
  if [ -n "${RB2C_INSTALL_DIR:-}" ]; then
    BIN_DIR="$RB2C_INSTALL_DIR"
  elif [ "$(id -u)" -eq 0 ] || [ -w /usr/local/bin ]; then
    BIN_DIR=/usr/local/bin
  else
    BIN_DIR="$HOME/.local/bin"
  fi

  mkdir -p "$BIN_DIR" || fail "cannot create $BIN_DIR"
}

# The new file takes the place of the old one in one step, also when the old one is running.
install_linux() {
  cp "$TMP/$NAME/rb2c" "$BIN_DIR/.rb2c.new" || fail "cannot write to $BIN_DIR"
  chmod 0755 "$BIN_DIR/.rb2c.new"
  mv -f "$BIN_DIR/.rb2c.new" "$BIN_DIR/rb2c"
}

# The command finds the two rb2c for Linux next to itself, so they stay together, and the command is a link.
install_mac() {
  SHARE="${XDG_DATA_HOME:-$HOME/.local/share}/rb2c"

  mkdir -p "$SHARE" || fail "cannot create $SHARE"
  rm -rf "${SHARE:?}/$TAG"
  cp -R "$TMP/$NAME" "$SHARE/$TAG" || fail "cannot write to $SHARE"
  ln -sfn "$SHARE/$TAG/rb2c" "$BIN_DIR/rb2c" || fail "cannot write to $BIN_DIR"
}

next_step() {
  case ":$PATH:" in
    *":$BIN_DIR:"*) ;;
    *) warn "$BIN_DIR is not on your PATH; add it: export PATH=\"$BIN_DIR:\$PATH\"" ;;
  esac

  if [ "$PLATFORM" = darwin ]; then
    command -v docker >/dev/null 2>&1 || warn "rb2c needs Docker on a Mac: https://docs.docker.com/desktop"
  else
    command -v ruby >/dev/null 2>&1 || warn "rb2c needs Ruby 4.0 or newer to build; check and audit work without it"
  fi

  log "try it: rb2c build main.rb"
}

main() {
  need curl
  need tar
  need awk

  detect_platform
  resolve_tag

  TMP=$(mktemp -d)
  trap cleanup EXIT INT TERM

  download_and_verify
  pick_install_dir

  if [ "$PLATFORM" = darwin ]; then
    install_mac
  else
    install_linux
  fi

  ok "installed $BIN_DIR/rb2c ($TAG)"
  next_step
}

# All of the script has to be here before anything runs, so a download that stops in the middle does nothing.
main "$@"

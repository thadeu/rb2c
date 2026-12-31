#!/bin/sh
# Builds a script of this repository: packaging/apart.sh bench/app.rb tmp/app
#
# Its folder goes to another place first. Here, the Gemfile above it is the one of rb2c, and all of rb2c would go in.
set -e

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

cp -R "$(dirname "$1")/." "$work"
exe/rb2c build -o "$2" "$work/$(basename "$1")"

#!/bin/sh
# rb2c makes one file of itself: COMMIT=1a2b3c4 packaging/self.sh tmp/bin/rb2c
#
# The copy is outside of this repository, because the Gemfile here is only for the specs.
set -e

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

cp -R exe lib "$work"
[ -z "$COMMIT" ] || echo "$COMMIT" > "$work/lib/rb2c/commit"
echo 'load "#{__dir__}/exe/rb2c"' > "$work/main.rb"

ruby exe/rb2c build -o "$1" "$work"

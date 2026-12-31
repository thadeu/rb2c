#!/bin/sh
# rb2c makes one file of itself: packaging/self.sh tmp/bin/rb2c
#
# The copy is outside of this repository, because the Gemfile here is only for the specs.
set -e

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

cp -R exe lib "$work"
echo 'load "#{__dir__}/exe/rb2c"' > "$work/main.rb"

ruby exe/rb2c build -o "$1" "$work"

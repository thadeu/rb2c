#!/bin/bash
# What a normal app calculates, with Ruby, YJIT and rb2c. In the image of `make shell`: bench/common.sh

set -eu
cd "$(dirname "$0")/.."

folder=$(mktemp -d)
exe/rb2c ext bench/common.rb "$folder/c" > /dev/null

ruby -W0 bench/common.rb > "$folder/ruby"
ruby -W0 --yjit bench/common.rb > "$folder/yjit"
ruby -W0 "$folder/c/main.rb" > "$folder/rb2c"

echo '| | Ruby | YJIT | rb2c |'
echo '|---|---|---|---|'
paste -d'|' "$folder/ruby" "$folder/yjit" "$folder/rb2c" |
  awk -F'|' '$3 != $6 || $3 != $9 { print "other answers: " $1; exit 1 } { print "| " $1 " | " $2 " | " $5 " | " $8 " |" }'

#!/bin/bash
# The same calculation in Ruby, Rust and Go, as programs and as web servers: bench/option/run.sh [build] [program] [web]
# Every one is one file, and runs in a Debian without Ruby, with 4 CPUs.

set -eu
cd "$(dirname "$0")/../.."

APP="$PWD"
OUT="$APP/tmp/option"
CLEAN=debian:13-slim

build() {
  mkdir -p "$OUT"
  docker build -q --target ruby -t option-ruby bench/option
  docker build -q --target load -t option-load bench/option

  docker run --rm --cpus=4 -v "$APP":/app -w /app golang:1.27 go build -ldflags="-s -w" -o tmp/option/go bench/option/main.go
  docker run --rm --cpus=4 -v "$APP":/app rust:1.92-slim sh -c '
    cp -r /app/bench/option/rust /tmp/rust && cd /tmp/rust && cargo build -q --release && cp target/release/option /app/tmp/option/rust'

  for one in one many web web_kino; do
    docker run --rm --cpus=4 -v "$APP":/app -w /app option-ruby packaging/apart.sh "bench/option/$one.rb" "tmp/option/$one"
  done
}

# The middle of 7 rounds, for the whole process: it starts, calculates and ends.
program() {
  docker run --rm --cpus=4 -v "$OUT":/bin/option:ro $CLEAN bash -c '
    cd /bin/option
    ./one 1 > /dev/null
    ./many 1 > /dev/null

    for round in 1 2 3 4 5 6 7; do
      for run in "rust 1 4000" "go 1 4000" "one 4000" "rust 4 4000" "go 4 4000" "many 4000"; do
        start=${EPOCHREALTIME/./}
        answer=$(./$run)
        echo "$run|$(( (${EPOCHREALTIME/./} - start) / 1000 ))|$answer"
      done
    done > /tmp/rounds

    cut -d"|" -f1 /tmp/rounds | sort -u | while read -r run; do
      grep "^$run|" /tmp/rounds | sort -t"|" -k2 -n | sed -n 4p | tr "|" "\t"
    done'

  for yjit in 0 1; do
    for one in one many; do
      docker run --rm --cpus=4 -e RUBY_YJIT_ENABLE=$yjit -v "$APP":/app:ro -w /app/bench/option option-ruby \
        bash -c "TIMEFORMAT='ruby $one, yjit=$yjit: %R s'; time ruby -W0 $one.rb 4000 > /dev/null"
    done
  done
}

serve() {
  local name=$1
  shift

  docker run -d --rm --name option-server --cpus=4 --cpuset-cpus=0-3 -v "$OUT":/bin/option:ro -v "$APP/bench/option":/code:ro \
    -e RUBY_YJIT_ENABLE=1 "$@" > /dev/null

  docker run --rm --network container:option-server --cpuset-cpus=6-9 -e NAME="$name" option-load bash -c '
    until curl -sf localhost:3000/ > /dev/null; do sleep 0.1; done

    for path in / /price; do
      wrk -t4 -c32 -d1s "http://localhost:3000$path" > /dev/null
      wrk -t4 -c32 -d4s --latency "http://localhost:3000$path" > /tmp/load
      awk -v name="$NAME $path" "/Requests.sec/ { all = \$2 } /50%/ { half = \$2 } /99%/ { most = \$2 }
        /Non-2xx|Socket errors/ { bad = \$0 } END { print name, all \" req/s\", half, most, bad }" /tmp/load
    done'

  echo "$name memory: $(docker stats --no-stream --format '{{.MemUsage}}' option-server | cut -d/ -f1)"
  docker stop -t 1 option-server > /dev/null
}

web() {
  serve rust $CLEAN /bin/option/rust web
  serve go $CLEAN /bin/option/go web
  serve 'rb2c, 1 process' $CLEAN /bin/option/web
  serve 'rb2c + ract, 1 process, 4 threads' -e MODE=go $CLEAN /bin/option/web
  serve 'rb2c + ract, 1 process, 16 threads' -e MODE=go -e THREADS=16 $CLEAN /bin/option/web
  serve 'rb2c, 4 processes' -e WORKERS=4 $CLEAN /bin/option/web
  serve 'rb2c + kino, 4 ractors' $CLEAN /bin/option/web_kino
  serve 'rb2c + kino, 4 ractors, lanes' -e LANES=1 $CLEAN /bin/option/web_kino
  serve 'ruby + yjit, 4 processes' -e WORKERS=4 -w /code option-ruby ruby -W0 web.rb
  serve 'ruby + yjit + kino, 4 ractors' -w /code option-ruby ruby -W0 web_kino.rb
}

for step in "${@:-build program web}"; do
  for one in $step; do $one; done
done

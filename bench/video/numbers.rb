# frozen_string_literal: true

# What was measured: docs/benchmarks.md has the same numbers, and says how.
module Numbers
  Server = Data.define(:name, :how, :rate, :last, :color)

  # Requests per second, and the time in milliseconds for 99% of the answers
  SERVERS = [
    Server.new(name: 'Go', how: 'net/http', rate: 4988, last: 24.0, color: Shapes::GREY),
    Server.new(name: 'Rust', how: 'axum', rate: 4620, last: 12.1, color: Shapes::GREY),
    Server.new(name: 'Ruby + rb2c', how: 'Puma', rate: 4191, last: 19.1, color: Shapes::BLUE),
    Server.new(name: 'Ruby + YJIT', how: 'Puma', rate: 1091, last: 57.8, color: Shapes::RED),
  ].freeze

  RUST = SERVERS[1]
  AFTER = SERVERS[2]
  BEFORE = SERVERS[3]

  # The same Rust server, for a route that only answers "ok"
  EMPTY = 469_216

  CPUS = 4
  YEARS = 100
  DAYS = 252
  DRAWS = 12

  # Random numbers for each request. Each one is a `*`, a `%`, a `/` and a `+`, and each day has 4 more
  RANDOM = YEARS * DAYS * DRAWS
  WORK = (RANDOM * 4) + (YEARS * DAYS * 4)
end

# frozen_string_literal: true

# Runs each case in its own process, and prints the median. Use `make bench`, which also builds the Rust and the Go.

require 'open3'
require_relative 'unit'

FOLDER = 'tmp/bench'
APP = 'bench/app.rb'

MODES = {
  'Ruby' => ['ruby', APP],
  'YJIT' => ['ruby', '--yjit', APP],
  'naive C' => ['ruby', '-r./bench/work', "-r./#{FOLDER}/naive", APP],
  'rb2c ext' => ['ruby', '--yjit', "#{FOLDER}/ext/main.rb"],
  'rb2c binary' => ["./#{FOLDER}/app"],
  'Rust' => ["./#{FOLDER}/rust"],
  'Go' => ["./#{FOLDER}/go"],
}.freeze

ALL = MODES.keys.freeze
CASES = { 'primes' => ALL, 'mandel' => ALL, 'pretty' => ALL - ['naive C', 'Rust', 'Go'], 'fib' => ALL - ['naive C'],
          'loudness' => ALL - ['naive C'], 'bytes' => ALL - ['naive C'],
          'report' => ALL - ['naive C', 'Rust', 'Go'], }.freeze
SLOW = ['Ruby', 'naive C'].freeze

def run(*command)
  output, status = Open3.capture2(*command)
  abort "#{command.join(' ')} failed" unless status.success?

  output
end

def now = Process.clock_gettime(Process::CLOCK_MONOTONIC, :float_millisecond)
def middle(list) = list.sort[list.size / 2]

# The first rounds are for the JIT.
def measure(mode, name)
  warm, rounds = SLOW.include?(mode) ? [1, 4] : [4, 9]
  rows = run(*MODES[mode], name, (warm + rounds).to_s).lines.map(&:split)

  [middle(rows.drop(warm).map { |time, _| time.to_f }), rows.map(&:last).uniq]
end

def start(command)
  times = Array.new(15) do
    first = now
    run(*command)

    now - first
  end

  middle(times)
end

def row(*cells) = puts("| #{cells.join(' | ')} |")

def table(first, *others)
  row(first, *others)
  row(*Array.new(others.size + 1, '---'))
end

config = RbConfig::CONFIG.values_at('rubyhdrdir', 'rubyarchhdrdir').map { "-I#{it}" }
run('gcc', '-O2', '-w', '-fPIC', '-shared', *config, 'bench/naive.c', '-o', "#{FOLDER}/naive.so")
puts run('exe/rb2c', 'ext', APP, "#{FOLDER}/ext"), run('exe/rb2c', 'build', '--static', APP, "#{FOLDER}/app"), ''

table('', *MODES.keys)

CASES.each do |name, modes|
  found = modes.to_h { |mode| [mode, measure(mode, name)] }
  answers = found.values.flat_map(&:last).uniq
  abort "#{name}: the answers are not the same: #{answers}" if answers.size > 1

  row(name, *MODES.keys.map { |mode| found[mode] ? Unit.time(found[mode].first) : '' })
end

puts ''
table('', 'Size', 'Start and end')

{ 'rb2c binary' => 'app', 'Rust' => 'rust', 'Go' => 'go' }.each do |mode, file|
  row(mode, format('%.1f MB', File.size("#{FOLDER}/#{file}") / 1e6), Unit.time(start(MODES[mode])))
end

row('Ruby', '', Unit.time(start(MODES['Ruby'])))

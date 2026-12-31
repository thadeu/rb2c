# frozen_string_literal: true

# Calls every method with good and bad arguments, and prints what each one gives.
require_relative 'cases'
require_relative 'texts'

NUMBERS = [0, 1, -1, 2, 3, 7, -7, 48, 50, 62, 63, 64, 2**31, 2**53, (2**53) + 1, (2**62) - 1, 2**62, -(2**62), 2**63, 0.0, -0.0, 0.5, -2.5,
           3.0, 1e16, 1e300, Float::INFINITY, -Float::INFINITY, Float::NAN, Float::EPSILON, nil, :b, 3r].freeze
SMALL = [0, 1, 2, 3, 9, 17, 49, 50, 60, -4, 2.5, 'a'].freeze
ITEMS = [[], [1], [1, 2, 3], [5, -9, 40], [1.0], [0.1] * 10, [1e16, 1.0, -1e16], [1.5, 2], [1, 2.5], [1, nil], [nil], [2**62, 2**62], [2**70],
         [Float::NAN, 1.0], [Float::INFINITY, -Float::INFINITY], [:a], nil, 3, 'abc', 1..2].freeze
SETS = { [:arith, :divs, :fdivs, :compares] => [NUMBERS, NUMBERS], [:rounds, :roots, :logs, :isqrt] => [NUMBERS],
         [:power, :fpower] => [NUMBERS, SMALL + [0.5, -0.5, 1e300, Float::NAN]], [:shifts] => [NUMBERS, SMALL], [:gcd] => [NUMBERS.first(18) + [2.5], NUMBERS.first(18)],
         [:early, :skips, :nested, :nested_float, :swap, :whiles, :loops, :folds, :any, :all, :none, :counts, :constants,
          :rates, :fact, :even, :odd, :mixed,] => [SMALL + [25, 100, 97]], [:maybe_nil] => [SMALL + [0.1]], [:deep] => [[0, 5, 5_000, 1_000_000]],
         [:down] => [SMALL, SMALL], [:total, :rms, :biggest, :maps, :ends, :max, :min, :plain_sum, :placed, :same] => [ITEMS],
         [:squares, :ranges, :made] => [SMALL], [:filled] => [SMALL, [1, 2.5, nil, 2**70]], [:round_to] => [NUMBERS, [*-3..17, 40, 2.0, nil]],
         [:sliced, :sliced_max] => [ITEMS, [1, 2, 3, 100, 2**62, 2**64, 0, -1, 2.5, nil]], [:at] => [ITEMS, [0, 1, 2, -1, -3, 9, 1.0, nil]],
         [:where] => [ITEMS, [1, 2.5, nil]], [:dot] => [ITEMS, ITEMS], }.freeze

def show(value) = value.is_a?(Array) ? value.map { show(it) }.inspect : value.is_a?(Float) ? "#{value.class} #{[value].pack('G').unpack1('H*')}" : value.inspect

def try
  value = yield

  value.is_a?(Float) && value.nan? ? 'NaN' : show(value)
rescue SystemStackError => e
  e.class.to_s
rescue StandardError => e
  "#{e.class}: #{e.message}"
end

SETS.each do |names, lists|
  names.each do |name|
    lists.first.product(*lists.drop(1)).each { |args| puts "#{name}#{args.inspect} => #{try { Cases.public_send(name, *args) }}" }
  end
end

puts(try { Shape.new.area(30) }, try { Shape.new.side(3) }, try { Class.new(Shape).new.area(9) }, try { top_level(9) }, try { 5.top_level(1) })

random = Random.new(7)
puts(Array.new(3_000) { random.rand(-1000.0..1000.0) }.flat_map { |x| [1, 2, 3, 7, 14].map { try { Cases.round_to(x, it) } } })

SOUND = Array.new(20_000) { |i| (Math.sin(i / 50.0) * 9_000 * (i % 700) / 700).to_i }
[160, 7, 1, 0, 2.5, -3, nil, 'a', 2**70].each do |bars|
  [SOUND, SOUND.map(&:to_f), [0] * 500, [], [1, nil], nil].each { |list| puts "peaks #{bars.inspect} #{try { Wave.new(bars).peaks(list) }}" }
  puts [try { Wave.new(bars).scaled(9) }, try { Wave.new(bars).through(9) }, try { Wave.new(bars, [1, 2]).items }, try { Wave.new(bars, [1.5]).items }]
end

puts(try { Settings.scaled(4) }, Ractor.new { Settings.scaled(4) }.value, try { Wave.allocate.scaled(3) }, try { Class.new(Wave).new(2).through(3) })
wave = Wave.new(1)
waiting = Thread.new { wave.wait(5) }
Thread.pass until waiting.status == 'run' || waiting.stop?
wave.bars = 9
puts waiting.join(10) ? 'it saw the new value' : 'it never saw it'
same = [5, 6]
puts Cases.same(same).equal?(same)
GC.stress = true
puts [try { Wave.new(5).peaks(SOUND.first(200)) }, try { Cases.made(20) }, try { Cases.ranges(20) }]
GC.stress = false

puts(try { ONE.only_here(4) }, try { 5.only_here(4) }, try { nil.only_here(4) })
puts(try { Cases.forever(1) }, Thread.new { try { Cases.forever(1) } }.value, Thread.new { try { Cases.deep(500_000) } }.value)
puts(try { Cases.gcd(1) }, try { Cases.gcd(1, 2, 3) }, Cases.method(:gcd).arity)

# Another thread must be able to run, and a Timeout must stop a long loop.
require 'timeout'
start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
puts(try { Timeout.timeout(0.2) { Cases.loops(10**17) } })
puts Process.clock_gettime(Process::CLOCK_MONOTONIC) - start < 1

# In Ractors, with a GC in the middle.
puts Array.new(4) { |i| Ractor.new(i) { |n| [Cases.nested(300 + n), Array.new(1_000) { it.to_s }.size, GC.start, Cases.nested(200)] } }.map(&:value).inspect

require_relative 'texts_run'
require_relative 'arguments_run'
require_relative 'rows_run'

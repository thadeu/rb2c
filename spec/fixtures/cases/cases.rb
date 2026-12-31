# frozen_string_literal: true

module Cases
  LIMIT = 50
  RATE = 1.5
  BIG = LIMIT * 1_000

  def self.add(a, b) = loop_once { a + b }
  def self.arith(a, b)
    total = 0
    3.times { |i| total += a * b - i }
    total
  end

  def self.divs(a, b)
    out = 0
    2.times { out = (a / b) + (a % b) }
    out
  end

  def self.fdivs(a, b)
    out = 0.0
    2.times { out = (a / b) + (a % b) }
    out
  end

  def self.power(a, b)
    out = 0
    2.times { out = a**b }
    out
  end

  def self.fpower(a, b)
    out = 0.0
    2.times { out = a**b }
    out
  end

  def self.shifts(a, b)
    out = 0
    2.times { out = (a << b) ^ (a >> b) | (a & b) }
    out
  end

  def self.compares(a, b)
    count = 0
    count += 1 if a < b
    count += 2 if a == b
    count += 4 if a >= b
    count += 8 unless a != b
    2.times { count += 16 if a <= b && !(a > b) || a == 3 }
    count
  end

  def self.rounds(a)
    out = 0
    2.times { out += a.floor + a.ceil + a.round + a.to_i }
    out
  end

  def self.roots(a)
    out = 0.0
    2.times { out += Math.sqrt(a) }
    out
  end

  def self.logs(a)
    out = 0.0
    2.times { out += Math.log(a) + Math.exp(a / 100.0) + Math.sin(a) + Math.tanh(a) }
    out
  end

  def self.isqrt(a)
    out = 0
    2.times { out += Integer.sqrt(a) }
    out
  end

  def self.early(a)
    a.times do |i|
      return i if i * i > a
    end

    -1
  end

  def self.maybe_nil(a)
    1.upto(20) { |i| return i * a if i * a > 30 }

    nil
  end

  def self.skips(n)
    total = 0
    n.times do |i|
      next if i.odd?
      break if i > 40

      total += i
    end
    total
  end

  def self.nested(n)
    (0...n).sum { |i| (0..i).sum { |j| j.even? ? j : -j } }
  end

  def self.nested_float(n)
    (0..n).sum { |i| (0..i).sum { |j| (i * 0.1) + (j * 1e16) - (j * 1e16) } }
  end

  def self.swap(n)
    a = 0
    b = 1
    n.times { a, b = b, a + b }
    a
  end

  def self.whiles(n)
    i = 0
    i += 1 while i * i < n
    j = 10
    until j <= 0
      j -= 3
      next if j == 4
      i += j
    end
    i
  end

  def self.down(a, b)
    out = 0
    a.downto(b) { |i| out = (out * 3) + i }
    out
  end

  def self.loops(n)
    i = 0
    loop do
      i += 7
      break if i > n
    end
    i
  end

  def self.folds(n) = (1..n).reduce(1) { |total, i| total * i }
  def self.any(n) = (1..n).any? { |i| i * i == n }
  def self.all(n) = (1..n).all? { |i| i < LIMIT }
  def self.none(n) = (2..Math.sqrt(n)).none? { |i| (n % i).zero? }
  def self.counts(n) = (0...n).count { it % 3 == 1 }
  def self.constants(n) = (0..n).sum { |i| i * BIG }
  def self.rates(n) = (1..n).sum { |i| i * RATE }

  def self.total(list) = list.sum { |x| x * 2 }
  def self.rms(list) = Math.sqrt(list.sum { |x| x * x } / list.size)
  def self.at(list, i)
    out = 0
    2.times { out = i }
    list[out]
  end

  def self.biggest(list)
    best = list[0]
    list.each { |x| best = x if x > best }
    best
  end

  def self.where(list, value)
    list.each_with_index { |x, i| return i if x == value }
    -1
  end

  def self.dot(a, b)
    out = 0.0
    a.each_with_index { |x, i| out += x * b[i] }
    out
  end

  def self.maps(list) = list.map { |x| x * 2 }
  def self.squares(n) = n.times.map { |i| next 0 if i == 2; i * i }
  def self.ranges(n) = (1..n).map { |i| i / 4.0 }
  def self.filled(n, x) = Array.new(n, x)
  def self.made(n) = Array.new(n) { |i| i * 0.5 }
  def self.sliced(list, n) = list.each_slice(n).map { |part| part.sum { |x| x * x } / part.size.to_f }
  def self.sliced_max(list, n) = list.each_slice(n).sum { |part| part.max - part.min }
  def self.ends(list) = list.first + list.last
  def self.max(list) = list.max
  def self.min(list) = list.min
  def self.plain_sum(list) = list.sum
  def self.placed(list) = list.each_with_index.map { |x, i| x * i }
  def self.round_to(x, n) = (1..2).sum { |i| (x / i).round(n) }
  def self.same(list) = list.sum > 1 ? list : list.map { |x| x + 1 }

  def self.gcd(a, b) = b.zero? ? a : gcd(b, a % b)
  def self.fact(n) = n < 2 ? 1 : n * fact(n - 1)
  def self.even(n) = n.zero? ? true : odd(n - 1)
  def self.odd(n) = n.zero? ? false : even(n - 1)
  def self.deep(n) = n.zero? ? 0 : 1 + deep(n - 1)

  def self.forever(n) = forever(n > 0 ? 1 : 2)

  def self.mixed(n)
    3.times { |i| return 'text' if i > n }
    n > 5 ? 1 : 2.5
  end
end

# The same as a normal class, with private methods and a subclass.
class Shape
  def area(n) = (1..n).sum { |i| side(i) }

  private

  def side(i) = (1..i).count { |j| j.odd? }
end

# Instance variables: of each type, changed while it runs, or never set.
class Wave
  attr_accessor :bars, :list

  def initialize(bars, list = nil)
    @bars = bars
    @list = list
  end

  def peaks(samples)
    size = (samples.size / @bars.to_f).ceil

    rms = samples.each_slice(size).map do |slice|
      Math.sqrt(slice.sum { |s| s * s } / slice.size.to_f)
    end

    loudest = rms.max.to_f
    return Array.new(rms.size, 0.0) if loudest.zero?

    rms.map { |value| (value / loudest).round(3) }
  end

  def scaled(n) = (1..n).sum { |i| i * @bars }
  def items = @list.sum { |x| x * @bars }
  def through(n) = (1..n).sum { |i| one(i) }
  def one(i) = i + @bars

  # Another thread changes @bars, so this ends
  def wait(n)
    count = 0
    count += 1 while @bars < n
    count > 0
  end
end

class Settings
  @scale = 3

  def self.scaled(n) = (1..n).sum { |i| i * @scale }
end

def top_level(n) = (1..n).sum { |i| i * i }

# Here self is an object and not a class, so the method stays in Ruby.
ONE = Object.new
ONE.instance_eval do
  def only_here(n) = (1..n).sum { |i| i * 2 }
end

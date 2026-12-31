# frozen_string_literal: true

# The same file for Ruby, rb2c and Spinel. bench/calc/run.rb runs it.
module Calc
  TABLE = Array.new(256) do |index|
    value = index
    8.times { value = value.odd? ? 0xedb88320 ^ (value >> 1) : value >> 1 }
    value
  end

  # A call option, by Monte Carlo
  def self.option(seed, count)
    total = 0.0
    count.times do
      price = 100.0
      252.times do
        noise = -6.0
        12.times do
          seed = seed * 16_807 % 2_147_483_647
          noise += seed / 2_147_483_647.0
        end
        price += price * (0.0002 + (0.0126 * noise))
      end
      total += price - 105.0 if price > 105.0
    end
    total
  end

  def self.prime(number)
    return false if number < 2

    divisor = 2
    while divisor * divisor <= number
      return false if (number % divisor).zero?

      divisor += 1
    end
    true
  end

  def self.primes(limit)
    (0...limit).count { |number| prime(number) }
  end

  def self.steps(cr, ci)
    zr = 0.0
    zi = 0.0
    count = 0
    while count < 100 && (zr * zr) + (zi * zi) <= 4.0
      zr, zi = (zr * zr) - (zi * zi) + cr, (2.0 * zr * zi) + ci
      count += 1
    end
    count
  end

  def self.mandel(side)
    (0...side).sum do |row|
      ci = (row * 2.0 / side) - 1.0
      (0...side).sum { |column| steps((column * 3.0 / side) - 2.0, ci) }
    end
  end

  def self.fib(number)
    number < 2 ? number : fib(number - 1) + fib(number - 2)
  end

  def self.loudness(samples)
    Math.sqrt(samples.sum { |sample| sample * sample } / samples.size)
  end

  def self.crc(text)
    crc = 0xffffffff
    text.each_byte { |byte| crc = TABLE[(crc ^ byte) & 0xff] ^ (crc >> 8) }
    crc ^ 0xffffffff
  end

  # Lists of lists
  def self.matrix(size)
    a = Array.new(size) { |i| Array.new(size) { |j| (i + j) * 0.5 } }
    b = Array.new(size) { |i| Array.new(size) { |j| (i - j) * 0.25 } }
    trace = 0.0
    size.times do |i|
      size.times do |j|
        sum = 0.0
        size.times { |k| sum += a[i][k] * b[k][j] }

        trace += sum if i == j
      end
    end

    trace
  end

  # Text and a Hash, with no numbers
  def self.words(count)
    seen = Hash.new(0)
    count.times { |i| seen["word#{i % 1000}"] += 1 }
    seen.size + seen['word7']
  end
end

def clock
  Process.clock_gettime(Process::CLOCK_MONOTONIC)
end

def measure(name)
  answer = ''
  times = []
  8.times do
    start = clock
    answer = yield.to_s
    times << ((clock - start) * 1000.0)
  end
  best = times.last(5).sort
  puts "#{name} #{format('%.4f', best[2])} #{answer}"
end

samples = Array.new(1_000_000) { |i| (((i * 7919) % 2000) - 1000) / 1000.0 }
text = 'Go in Ruby. ' * 87_382

measure('option') { Calc.option(1, 2_000) }
measure('primes') { Calc.primes(300_000) }
measure('mandel') { Calc.mandel(400) }
measure('fib') { Calc.fib(30) }
measure('loudness') { Calc.loudness(samples) }
measure('crc') { Calc.crc(text) }
measure('matrix') { Calc.matrix(120) }
measure('words') { Calc.words(300_000) }

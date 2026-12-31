# frozen_string_literal: true

require_relative 'unit'

# Calculations that a normal app has, in normal Ruby. bench/common.sh runs them with Ruby, with YJIT and with rb2c.
module Common
  # How close two embeddings are
  def self.cosine(one, other)
    both = 0.0
    left = 0.0
    right = 0.0

    one.size.times do |i|
      both += one[i] * other[i]
      left += one[i] * one[i]
      right += other[i] * other[i]
    end

    both / (Math.sqrt(left) * Math.sqrt(right))
  end

  # The nearest of many places, in km
  def self.nearest(lats, lons, lat, lon)
    best = 1e18

    lats.size.times do |i|
      across = (lons[i] - lon) * Math.cos((lats[i] + lat) / 2)
      down = lats[i] - lat
      far = Math.sqrt((across * across) + (down * down)) * 6371.0
      best = far if far < best
    end

    best
  end

  # What to pay each month, by trying
  def self.loan(value, rate:, months: 360)
    low = 0.0
    high = value

    100.times do
      pay = (low + high) / 2
      left = value
      months.times { left = (left * (1.0 + rate)) - pay }
      left.positive? ? low = pay : high = pay
    end

    low
  end

  def self.average(list, days)
    Array.new(list.size - days) do |i|
      total = 0.0
      days.times { |day| total += list[i + day] }
      total / days
    end
  end

  # How many letters are different, Levenshtein
  def self.distance(one, other)
    row = Array.new(other.bytesize + 1) { it }

    one.bytesize.times do |i|
      last = i
      row[0] = i + 1

      1.upto(other.bytesize) do |j|
        cost = last + change(one, i, other, j - 1)
        last = row[j]
        row[j] = least(cost, last, row[j - 1])
      end
    end

    row.last
  end

  def self.change(one, i, other, j) = one.getbyte(i) == other.getbyte(j) ? 0 : 1

  def self.least(changed, added, removed) = [changed, added + 1, removed + 1].min

  def self.adler(text)
    a = 1
    b = 0

    text.each_byte do |byte|
      a = (a + byte) % 65_521
      b = (b + a) % 65_521
    end

    (b << 16) | a
  end

  # Red, green and blue to grey
  def self.grey(pixels)
    out = ''.b

    (pixels.bytesize / 3).times do |i|
      red = pixels.getbyte(i * 3) * 299
      green = pixels.getbyte((i * 3) + 1) * 587
      out << ((red + green + (pixels.getbyte((i * 3) + 2) * 114)) / 1000)
    end

    out
  end

  def self.words(texts) = texts.map { |text| text.downcase.split.tally }
end

random = Random.new(1)
one, other, lats, lons, prices = [1536, 1536, 10_000, 10_000, 5_000].map { |size| Array.new(size) { random.rand } }
bytes = random.bytes(300_000)
text = 'the quick brown fox jumps over the lazy dog ' * 5

{
  '100 embeddings of 1536 numbers, cosine' => -> { Array.new(100) { Common.cosine(one, other) }.sum },
  'the nearest of 10,000 places' => -> { Common.nearest(lats, lons, 0.5, 0.5) },
  'the payment of a loan, 360 months' => -> { Common.loan(250_000.0, rate: 0.008) },
  'moving average of 5000 prices, 30 days' => -> { Common.average(prices, 30).sum },
  'two texts of 220 letters, Levenshtein' => -> { Common.distance(text, text.tr('f', 'b')) },
  'checksum of 300 KB' => -> { Common.adler(bytes) },
  'an image of 100,000 pixels to grey' => -> { Common.grey(bytes).sum },
  'count the words of 200 texts' => -> { Common.words([text] * 200).size },
}.each do |name, work|
  times = Array.new(40) do
    start = Process.clock_gettime(Process::CLOCK_MONOTONIC, :float_millisecond)
    work.call

    Process.clock_gettime(Process::CLOCK_MONOTONIC, :float_millisecond) - start
  end

  puts "#{name}|#{Unit.time(times.last(15).sort[7])}|#{work.call}"
end

# frozen_string_literal: true

# Plain Ruby, with no types and nothing written for rb2c.
module Work
  LIMIT = 800_000
  PIECES = 16
  SIDE = 512
  KEY = 'key!'

  # The table of CRC-32.
  TABLE = Array.new(256) do |index|
    8.times.reduce(index) { |value, _| value.odd? ? 0xedb88320 ^ (value >> 1) : value >> 1 }
  end.freeze

  def self.prime(number)
    return false if number < 2

    divisor = 2

    while divisor * divisor <= number
      return false if (number % divisor).zero?

      divisor += 1
    end

    true
  end

  # The same question, as most people write it.
  def self.pretty_prime(number) = number > 1 && (2..Integer.sqrt(number)).none? { |divisor| (number % divisor).zero? }

  def self.primes(piece)
    size = LIMIT / PIECES
    first = piece * size

    (first...(first + size)).count { |number| prime(number) }
  end

  def self.pretty(piece)
    size = LIMIT / PIECES
    first = piece * size

    (first...(first + size)).count { |number| pretty_prime(number) }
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

  def self.mandel(piece)
    rows = SIDE / PIECES

    ((piece * rows)...((piece + 1) * rows)).sum do |row|
      ci = (row * 2.0 / SIDE) - 1.0

      (0...SIDE).sum { |column| steps((column * 3.0 / SIDE) - 2.0, ci) }
    end
  end

  def self.fib(number) = number < 2 ? number : fib(number - 1) + fib(number - 2)

  # How loud a piece of sound is.
  def self.loudness(samples) = Math.sqrt(samples.sum { |sample| sample * sample } / samples.size)

  # What a WebSocket does with each message.
  def self.mask(text)
    result = text.b
    result.bytesize.times { |index| result.setbyte(index, result.getbyte(index) ^ KEY.getbyte(index % 4)) }

    result
  end

  def self.crc(text)
    crc = 0xffffffff
    text.each_byte { |byte| crc = TABLE[(crc ^ byte) & 0xff] ^ (crc >> 8) }

    crc ^ 0xffffffff
  end

  # Hashes, strings and JSON: this stays in Ruby.
  def self.report(piece)
    orders = JSON.parse(ORDERS)
    totals = Hash.new(0)
    orders.each { |order| totals[order['city'].upcase] += order['price'] * (piece + 1) }

    totals.sort_by { |city, total| [-total, city] }.map { |city, total| "#{city}: #{total}" }.join(', ').size
  end
end

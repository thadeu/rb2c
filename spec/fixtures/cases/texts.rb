# frozen_string_literal: true

require 'zlib'

# Strings as bytes, tables, and what `chunky_png`, `websocket-driver` and Base62 do.
module Texts
  ALPHABET = '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz'
  TABLE = Array.new(256) { |i| (i * 7) ^ 0x5a }.freeze
  WEIGHTS = [3, 1, 4, 1, 5].freeze
  RATES = [0.5, 1.25].freeze
  LATE = [1, 2, 3]

  module Color
    extend self

    WHITE = 0xffffffff

    def gray(teint) = (teint << 24) | (teint << 16) | (teint << 8) | 0xff
    def pick(value) = value > 127 ? WHITE : gray(value)
  end

  # The same name in many places: only the place that reads it says which one it is
  module Names
    LIMIT = 5
    LOOP = Color::WHITE
    TWICE = LIMIT * 2
    EARLY = 1 if ENV.key?('NEVER')
    EARLY ||= 2
    MAYBE = [1, 2].size == 2 ? 7 : 8
    MAX_WBITS = 99

    class Inner
      LIMIT = 6
      LOOP = Names::LOOP

      def limit(value) = value + LIMIT
      def outer(value) = value + Names::LIMIT
      def twice(value) = value + TWICE
      def loop_value(value) = value + LOOP
      def outside(value) = value + ::File::SEEK_END
      def wbits(value) = value + Zlib::MAX_WBITS
      def early(value) = value + EARLY
      def maybe(value) = value + MAYBE
    end

    class Child < Inner
      def limit(value) = value * LIMIT
      def inherited(value) = value + LIMIT
    end

    class << self
      LIMIT = 70

      def hidden(value) = value + LIMIT
    end
  end

  module Helper
    module_function

    def double(value) = value * 2
    def twice(value) = double(value) + double(1)
  end

  class << self
    def byte_sum(text)
      total = 0
      text.each_byte { |byte| total += byte }

      total
    end

    def hash(text)
      hash = 5381
      text.bytes.each { |byte| hash = ((hash * 33) ^ byte) & 0xffffffff }

      hash
    end

    def words(text)
      count = 0
      inside = false
      i = 0

      while i < text.bytesize
        space = text.getbyte(i) <= 32
        count += 1 if !space && !inside
        inside = !space
        i += 1
      end

      count
    end

    def checksum(text)
      crc = 0xffffffff
      text.each_byte { |byte| crc = (crc >> 8) ^ TABLE[(crc ^ byte) & 0xff] }

      crc ^ 0xffffffff
    end

    def at_byte(text, place) = text.getbyte(place)
    def char(place) = ALPHABET[place]
    def weight(place) = WEIGHTS[place]
    def rate(place) = RATES[place]
    def late(place) = LATE[place]

    def base62(value)
      out = ''.b

      while value.positive?
        out << ALPHABET.getbyte(value % 62)
        value /= 62
      end

      out.reverse
    end

    def letters(value)
      out = +''
      out << ALPHABET[value % 62] << ALPHABET[value / 62 % 62] if value >= 0

      out
    end

    def mask(payload, key)
      result = payload.dup
      payload.bytesize.times { |i| result.setbyte(i, payload.getbyte(i) ^ key.getbyte(i % 4)) }

      result
    end

    def masked(payload, key)
      payload.b.tap { |result| result.bytesize.times { |i| result.setbyte(i, result.getbyte(i) ^ key.getbyte(i % key.bytesize)) } }
    end

    # These change the string of the user, and then can give up: it has to be as before for Ruby
    def shift(text, amount)
      text.bytesize.times { |i| text.setbyte(i, text.getbyte(i) + amount) }

      text.bytesize
    end

    def until_zero(text, limit)
      i = 0

      while i < limit
        text.setbyte(i, 100 / (text.getbyte(i) - 48))
        i += 1
      end

      i
    end

    def swap_bytes(one, other)
      one.bytesize.times do |i|
        byte = one.getbyte(i)
        one.setbyte(i, other.getbyte(i))
        other.setbyte(i, byte)
      end

      one.bytesize
    end

    def set(text, place, value) = text.setbyte(place, value)

    def fill_twice(text, value)
      fill(text, value)
      fill(text, value + 1)
      text.getbyte(9)
    end

    def fill(text, value)
      for i in 0...text.bytesize do text.setbyte(i, value) end

      value
    end

    def average(text, from, before, size)
      for i in 1..size do
        left = i > 2 ? text.getbyte(from + i - 2) : 0
        up = before ? text.getbyte(before + i) : 0
        text.setbyte(from + i, (text.getbyte(from + i) + ((left + up) >> 1)) & 0xff)
      end
    end

    def little(a, b) = (1..2).sum { [a, b, 3].max - [b, a].min } + [a].max
    def minus(a) = (1..2).sum { -(-1.5) + -(-a) } + -(-2).abs
    def little_float(a, b) = 2.times.sum { [a * 1.0, b * 0.5, -0.0].min } + [0.0, a * 0.0].max

    def missing(value) = value.nil? ? 0 : value + 1

    def kind(value)
      case value
      when 0 then 10
      when 1, 2 then 20
      when 3..9 then 30
      else raise ArgumentError, "no kind for #{value}"
      end
    end

    def named(text)
      case text.bytesize
      when 0 then 0
      when 1...4 then text.getbyte(0)
      else -1
      end
    end

    def same_text(one, other) = one.bytesize == other.bytesize && one == other
    def pack(value) = [value, value + 1, value * 300].pack('C*')
    def pack_long(value) = [value, 1].pack('N*')
    def pack_signed(value) = [value, -value].pack('xc*')
    def unpack(text) = text.unpack('C*').sum
    def unpack_long(text) = text.unpack('N*')
    def unpack_short(text) = text.unpack('v*').max
    def bytes(text) = text.bytes
    def chars(text) = text.bytesize + text.size
    def cut(text, from, size) = text.byteslice(from, size)
    def turned(text) = text.bytesize.zero? ? text.b : text.reverse
    def joined(text, other) = text.b + other.b
    def repeated(text, count) = text.b * count

    def pixels(list)
      out = []
      list.each_slice(3) { |r, g, b| out << Color.gray((r + g + b) / 3) }

      out
    end

    def slices(list, size)
      total = 0
      list.each_slice(size) { |a, b| total += (a * 3) - b }

      total
    end

    # `bytes` is a copy of how the string was, and `each_byte` reads it as it is now
    def spread(text)
      text.bytes.each_with_index { |byte, i| text.setbyte(i + 1, byte) if i + 1 < text.bytesize }

      text.each_byte { |byte| text.setbyte(1, byte) }
      text.getbyte(1)
    end

    def halves(list)
      out = []
      list.each { |value| out << (value / 2.0) }

      out
    end

    def histogram(text)
      counts = Array.new(8, 0)
      text.each_byte { |byte| counts[byte >> 5] += 1 }

      counts
    end

    def picked(list) = list.map { |value| Color.pick(value) }
    def helped(value) = Helper.twice(value)
    def unused(value, _other) = value + 1
    def secure_compare(one, other) = one.bytesize == other.bytesize && one.bytes.zip(other.bytes).sum { |a, b| a ^ b }.zero?
    def constant_time_sum(text) = text.each_byte.sum
  end
end

# frozen_string_literal: true

module Fuzz
  # What a call gives to a method, as Ruby code.
  module Values
    # The arguments: the usual ones, and the ones at the edge of what the C can do.
    USUAL = {
      int: ['0', '1', '2', '3', '-1', '-2', '7', '10', '-7', '61', '255', '256', '1000'],
      float: ['0.0', '-0.0', '1.0', '0.5', '-1.5', '2.5', '3.0', '0.1', '1.005', '0.285', '1e10'],
      str: ["'a'", "'0123456789'", "'ação é'", '"\\xff\\x00\\x80abc".b', "'x' * 300"],
    }.freeze
    EDGE = {
      int: ['65535', '2**31', '2**32', '2**53', '2**53 + 1', '2**61', '2**62 - 1', '2**62', '2**63 - 1', '-2**62',
            '-2**63', '2**64', '2**70',],
      float: ['1e16', '4e18', '1e300', '-1e-300', '5e-324', '2.0**53', 'Float::NAN', 'Float::INFINITY', '-Float::INFINITY'],
      str: ["''", '"\\xff\\xfe"', "'olá'.encode('UTF-16LE')", "'plain'.encode('US-ASCII')"],
    }.freeze

    # Frozen, or one `<<` and then some `*= 31` need all the memory
    WRONG = ['nil', "''.freeze", ':a', '[].freeze', '1.5', '2', '2**70', 'true', 'Float::NAN'].freeze
    MIXED = [*WRONG, '[1, nil]', '[1, 2.5]', '[nil]', "['a']", '[[]]', '[[1], nil]', '[[1], [2.5]]'].freeze
    # What a method can start with
    LOCALS = { ints: '[]', str: "''.b", floats: '[0.5]', grid: '[[1]]', chart: '[[0.5]]' }.freeze
    LISTS = { ints: :int, floats: :float, grid: :ints, chart: :floats }.freeze

    private

    # A list of lists is shorter
    def list(item) = "[#{Array.new(@random.rand(LISTS.key?(item) ? 4 : 7)) { value(item) }.join(', ')}]"

    def value(kind)
      return pick(LISTS.key?(kind) ? MIXED : WRONG) if @random.rand < 0.03
      return list(LISTS[kind]) if LISTS.key?(kind)

      one = pick((@random.rand < 0.85 ? USUAL : EDGE)[kind])
      return one unless kind == :str

      # Some strings are frozen, and some are as they are in the code
      pick([*["+(#{one})"] * 8, "(#{one}).freeze", one])
    end
  end
end

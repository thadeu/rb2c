# frozen_string_literal: true

module Fuzz
  # The ways to take an argument, and a call that gives them.
  module Ways
    # In a `def`, they have to be in this order
    ORDER = [:required, :optional, :missing, :key, :named].freeze
    KEYS = [:key, :named].freeze

    private

    def choose(kinds)
      ways = kinds.map { @random.rand < 0.5 ? :required : pick(ORDER) }.sort_by { ORDER.index(it) }

      @ways = ways.zip(kinds).map { |way, kind| way == :missing && kind != :int ? :optional : way }
    end

    # Sometimes without the last one that has a default.
    def values(kinds, keys)
      given = kinds.zip(@ways).each_with_index.select { |(_, way), _| KEYS.include?(way) == keys }
      given.pop if given.any? && given.last.first.last != :required && @random.rand < 0.3

      given.map { |(kind, _), place| "#{"a#{place}: " if keys}#{value(kind)}" }.join(', ')
    end

    # The `def`, and what comes first in the method.
    def first_lines(name)
      list = @given.zip(@ways)
      missing = list.filter_map { |(one, _), way| "#{one} ||= #{some_digit(0)}" if way == :missing }

      ["def #{name}(#{list.map { |(one, kind), way| argument(one, kind, way) }.join(', ')})", *missing]
    end

    def argument(name, kind, way)
      simple = { required: name, missing: "#{name} = nil", key: "#{name}:" }[way]
      return simple if simple

      # The constants come later in the program
      default = pick(self.class::WRITTEN[kind].grep_v(/[A-Z]{4}/))

      way == :named ? "#{name}: #{default}" : "#{name} = #{default}"
    end
  end
end

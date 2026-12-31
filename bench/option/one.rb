# frozen_string_literal: true

require_relative 'option'

count = Integer(ARGV.fetch(0, 4_000))

puts Option.show(Array.new(Option::PIECES) { Option.paths(Option.seed(it), count) }, count)

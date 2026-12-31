# frozen_string_literal: true

require 'json'
require_relative 'lib/numbers'

puts JSON.generate(sum: Numbers.squares(10), args: ARGV, c: Numbers.respond_to?(:__rb2c_0_squares, true))

# frozen_string_literal: true

require 'ract'
require_relative 'option'

count = Integer(ARGV.fetch(0, 4_000))

# Four tasks, with four pieces each
tasks = Array.new(4) do |task|
  Ract.go { Array.new(4) { Option.paths(Option.seed((task * 4) + it), count) } }
end

puts Option.show(Ract.all(tasks).flatten, count)

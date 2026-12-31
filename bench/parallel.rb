# frozen_string_literal: true

require 'ract'
require_relative 'work'

# 4 workers of Ract take the pieces from a chan.
class Pool
  include Ract::Async

  def run(name)
    jobs = Ract.make(:chan, Work::PIECES)
    sums = Ract.make(:chan, Work::PIECES)
    workers = Array.new(4) { go { jobs.each { |piece| sums << Work.public_send(name, piece) } } }

    Work::PIECES.times { |piece| jobs << piece }
    jobs.close
    Ract.all(workers)
    sums.close

    sums.each.sum
  end
end

Integer(ARGV[1]).times do
  start = Process.clock_gettime(Process::CLOCK_MONOTONIC, :float_millisecond)
  answer = Pool.new.run(ARGV[0])

  puts "#{Process.clock_gettime(Process::CLOCK_MONOTONIC, :float_millisecond) - start} #{answer}"
end

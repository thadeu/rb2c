# frozen_string_literal: true

require 'json'
require_relative 'work'

# app CASE ROUNDS: prints "milliseconds answer" for each round. `app` alone only starts and says ok.
if ARGV[0] == 'report'
  ORDERS = JSON.generate(Array.new(20_000) { |id| { id:, city: "city #{id % 97}", price: id % 1000 } }).freeze
end

SOUND = Array.new(1_000_000) { |index| Math.sin(index / 9.0) } if ARGV[0] == 'loudness'

TEXT = Array.new(1_000_000) { |index| index * index }.pack('C*') if ARGV[0] == 'bytes'

def work(name)
  case name
  when 'fib' then Work.fib(30)
  when 'loudness' then Work.loudness(SOUND).round(9)
  when 'bytes' then Work.crc(Work.mask(TEXT))
  when 'report' then Work.report(1)
  else Work::PIECES.times.sum { |piece| Work.public_send(name, piece) }
  end
end

if ARGV.empty?
  puts 'ok'
else
  Integer(ARGV[1]).times do
    start = Process.clock_gettime(Process::CLOCK_MONOTONIC, :float_millisecond)
    answer = work(ARGV[0])

    puts "#{Process.clock_gettime(Process::CLOCK_MONOTONIC, :float_millisecond) - start} #{answer}"
  end
end

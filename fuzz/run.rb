# frozen_string_literal: true

# Looks for a wrong answer with random programs: make fuzz, or make fuzz SEED=123 to run one of them again.
$LOAD_PATH.unshift(File.expand_path('../lib', __dir__))
require 'etc'
require_relative 'round'

# bash has a SECONDS of its own, but it does not export it
TIME = Integer(ENV.fetch('SECONDS', 60))
STOP = Process.clock_gettime(Process::CLOCK_MONOTONIC) + TIME

def late? = Process.clock_gettime(Process::CLOCK_MONOTONIC) > STOP

def fine?(seed)
  result = Fuzz::Round.new(seed).run
  $stdout.write("#{[result, *result.different].join("\n")}\n")

  result.different.empty?
end

given = ENV.fetch('SEED', '').split(',').map { Integer(it) }
exit(given.map { fine?(it) }.all?) if given.any?

# Processes, because the compiler is Ruby: threads would wait for each other
workers = Array.new(Integer(ENV.fetch('JOBS', 3))) do
  fork do
    fine = true
    fine &= fine?(Random.rand(1_000_000_000)) until late?

    exit(fine)
  end
end

exit(workers.map { Process.wait2(it).last.success? }.all?)

# frozen_string_literal: true

# Runs calc.rb with Ruby, with its two JITs and as a file of rb2c, and writes the table in a folder with the time of
# the run: year, day, month, hour and minute. Use `make calc`.
#
# Spinel does not run here. Its numbers, in spinel.txt, are of 202631121326 and are the reference.

require 'fileutils'
require 'open3'
require 'tmpdir'

HERE = __dir__
CALC = "#{HERE}/calc.rb".freeze
EXE = File.expand_path('../../exe/rb2c', HERE)

NAMES = { 'option' => 'Monte Carlo of an option', 'primes' => 'primes to 300,000', 'mandel' => 'Mandelbrot, 400 x 400',
          'fib' => '`fib(30)`', 'loudness' => 'loudness of 1,000,000 samples', 'crc' => 'CRC-32 of 1 MB',
          'matrix' => 'two matrices of 120 x 120', 'words' => 'text and a hash', }.freeze

def now = Process.clock_gettime(Process::CLOCK_MONOTONIC, :float_millisecond)
def middle(list) = list.sort[list.size / 2]

def run(*command)
  output, status = Open3.capture2e(*command)
  abort "#{command.join(' ')}: #{output}" unless status.success?

  output
end

# { 'fib' => [4.2, '832040'] }
def read(text) = text.lines.to_h { |line| line.split.then { |name, time, answer| [name, [time.to_f, answer]] } }

def time
  first = now
  yield

  now - first
end

def show(milliseconds)
  return "#{milliseconds.round(milliseconds < 10 ? 1 : 0)} ms" if milliseconds >= 1

  "#{(milliseconds * 1000).round} µs"
end

def megabytes(path) = "#{(File.size(path) / 1e6).round(1)} MB"

def build(name, text, folder, *)
  File.write("#{folder}/#{name}.rb", text)
  took = time { run(EXE, 'build', "#{folder}/#{name}.rb", '-o', "#{folder}/#{name}", *) }

  ["#{folder}/#{name}", took]
end

def times(file)
  { 'Ruby' => ['ruby', CALC], 'Ruby, YJIT' => ['ruby', '--yjit', CALC], 'Ruby, ZJIT' => ['ruby', '--zjit', CALC],
    'rb2c' => [file], }.transform_values { |command| read(run(*command)) }
end

def check(found)
  found.each_value do |rows|
    wrong = rows.reject { |name, (_, answer)| answer == found['Ruby'][name].last }
    abort "other answers: #{wrong.keys.join(', ')}" if wrong.any?
  end
end

def calculations(found)
  check(found)
  columns = found.merge('Spinel' => read(File.read("#{HERE}/spinel.txt")))

  [['', *columns.keys], ['---'] * (columns.size + 1),
   *NAMES.map { |name, title| [title, *columns.each_value.map { show(it[name].first) }] },]
end

def file(calc, built, folder)
  small, = build('hello', "puts 'hi'\n", folder)
  first = time { run(small) }
  start = middle(Array.new(30) { time { run(small) } })

  [['', 'rb2c'], ['---', '---'], ['The file of `puts`', megabytes(small)], ['The file of calc.rb', megabytes(calc)],
   ['Build of calc.rb', show(built)], ['First start', show(first)], ['Next starts', show(start)],]
end

def table(rows) = rows.map { "| #{it.join(' | ')} |" }.join("\n")

Dir.mktmpdir do |folder|
  ENV['HOME'] = folder
  calc, built = build('calc', File.read(CALC), folder)
  run(calc)

  # The clock of a container is in UTC, so `make calc` says the time
  stamp = ENV.fetch('NOW') { Time.now.strftime('%Y%d%m%H%M') }
  text = <<~TEXT
    # #{stamp}

    #{table(calculations(times(calc)))}

    #{table(file(calc, built, folder))}

    #{RUBY_DESCRIPTION}. The middle of the last 5 rounds of 8. All of them gave the same answers. The numbers of Spinel are of
    [202631121326](../202631121326/README.md).
  TEXT

  FileUtils.mkdir_p("#{HERE}/#{stamp}")
  File.write("#{HERE}/#{stamp}/README.md", text)
  puts text
end

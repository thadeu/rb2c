# frozen_string_literal: true

require 'open3'
require 'rb2c'
require 'tmpdir'
require_relative 'maker'

module Fuzz
  # One random program, with C and without it.
  class Round
    # The strings of the program are not frozen
    HEAD = File.read("#{__dir__}/head.rb").lines.drop(1).join
    TIME = 60

    Result = Data.define(:seed, :methods, :compiled, :calls, :inside, :different) do
      def to_s
        "seed #{seed}: #{methods} methods, #{compiled} in C, #{calls} calls, #{inside} answered by the C, " \
          "#{different.size} wrong"
      end
    end

    def initialize(seed, count = 100)
      @seed = seed
      @maker = Maker.new(seed, count)
    end

    def run
      Dir.mktmpdir do |folder|
        File.write("#{folder}/app.rb", @maker.program(HEAD))
        builder = RB2C::Builder.new("#{folder}/app.rb", "#{folder}/c")
        builder.extension
        compiled = builder.unit.entries.keys.map { it.title.split('#').last } & @maker.methods.keys

        compare(folder, compiled)
      end
    end

    private

    def compare(folder, compiled)
      count = "#{folder}/count"
      runs = { "#{folder}/app.rb" => {}, "#{folder}/c/main.rb" => { 'COUNT' => count } }
      threads = runs.map { |file, env| Thread.new { answers(file, env) } }

      # `value` raises the error here, once
      expected, found = threads.each { it.report_on_exception = false }.map(&:value)

      # What the C did not answer went to Ruby, as all the calls of the other methods
      inside = expected.size - File.read(count).to_i

      Result.new(seed: @seed, methods: @maker.methods.size, compiled: compiled.size, calls: expected.size, inside:,
                 different: different(expected, found))
    end

    def answers(file, env)
      out, status = limited(env, RbConfig.ruby, '-W0', file)
      out = out.b
      return out.lines(chomp: true) if status.success?

      raise "seed #{@seed}: #{File.basename(file)} ended with #{status}: #{out.lines.grep_v(/^f\d/).last(5).join}"
    end

    # A Mac has no `timeout` command
    def limited(env, *command)
      Open3.popen2e(env, *command) do |input, output, child|
        input.close
        watch = Thread.new { Process.kill(:KILL, child.pid) unless child.join(TIME) }
        out = output.read
        watch.join

        [out, child.value]
      end
    end

    # The first wrong answer of each method, with its code.
    def different(expected, found)
      wrong = expected.zip(found).reject { |one, other| one == other }.uniq { |one, _| one.split.first }

      wrong.map { |one, other| "#{@maker.methods[one.split.first]}Ruby: #{one}\nC:    #{other}\n" }
    end
  end
end

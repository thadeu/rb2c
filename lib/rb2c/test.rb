# frozen_string_literal: true

require 'English'
require 'rb2c/check'
require 'rb2c/outside'
require 'rb2c/screen'
require 'tmpdir'

module RB2C
  # `rb2c test`: the tests of the app, with its methods in C. The files stay as they are: Ruby gets the other text of
  # each one when it loads it.
  class Test
    include Outside

    def start(args)
      command = tests(args - ['./...'])

      Dir.mktmpdir do |folder|
        size = Screen.spin('ruby to C') { compile(folder) }
        warn "#{size} #{size == 1 ? 'method' : 'methods'} in C"

        system(outside.merge(variables(folder)), *command)
        tell(folder)
      end

      exit($CHILD_STATUS.exitstatus || 1)
    end

    private

    def tests(args)
      command = if File.directory?('spec') then ['rspec']
                elsif !File.directory?('test') then raise Error, 'there is no folder `spec` or `test` here'
                elsif File.file?('bin/rails') then ['bin/rails', 'test']
                elsif args.empty? then ['rake', 'test']
                else ['ruby', '-Ilib', '-Itest']
                end

      [*(['bundle', 'exec'] if File.file?('Gemfile')), *command, *args]
    end

    def compile(folder)
      unit = Unit.new(Check.ruby_of('.').map { File.realpath(it) })
      paths = unit.entries.keys.map(&:file).uniq
      return 0 if paths.empty?

      File.write("#{folder}/app.c", unit.c_code)
      shared("#{folder}/rb2c_app", *headers, "#{folder}/app.c")

      paths.each_with_index { |path, index| File.binwrite("#{folder}/#{index}.rb", unit.ruby_code(path)) }
      File.write("#{folder}/files", paths.join("\n"))

      unit.entries.size
    end

    def variables(folder)
      return {} unless File.file?("#{folder}/files")

      { 'RUBYOPT' => "#{outside.fetch('RUBYOPT') { ENV.fetch('RUBYOPT', nil) }} -r#{__dir__}/swap.rb".strip,
        'RB2C_SWAP' => folder, }
    end

    # The tests can pass and never load a file with a method in C. Then they say nothing about it.
    def tell(folder)
      paths = File.file?("#{folder}/files") ? File.readlines("#{folder}/files", chomp: true) : []
      missing = paths.reject.with_index { |_, index| File.exist?("#{folder}/#{index}.rb.loaded") }
      return if missing.empty?

      warn "the tests did not load: #{missing.map { it.delete_prefix("#{File.realpath('.')}/") }.join(', ')}"
    end
  end
end

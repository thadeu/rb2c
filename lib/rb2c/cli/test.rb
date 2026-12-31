# frozen_string_literal: true

require 'English'
require 'rb2c/cli/check'
require 'rb2c/cli/swapped'
require 'rb2c/machine/outside'
require 'rb2c/tui/screen'
require 'tmpdir'

module RB2C
  class CLI
    # `rb2c test`: the tests of the app, with its methods in C.
    class Test
      include Machine::Outside
      include Swapped

      def start(args)
        command = tests(args - ['./...'])

        Dir.mktmpdir do |folder|
          size = TUI::Screen.spin('ruby to C') { swap(Check.ruby_of('.'), folder) }
          warn "#{size} #{size == 1 ? 'method' : 'methods'} in C"

          system(outside.merge(swapped(folder)), *command)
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

      # The tests can pass and never load a file with a method in C. Then they say nothing about it.
      def tell(folder)
        paths = File.file?("#{folder}/files") ? File.readlines("#{folder}/files", chomp: true) : []
        missing = paths.reject.with_index { |_, index| File.exist?("#{folder}/#{index}.rb.loaded") }
        return if missing.empty?

        warn "the tests did not load: #{missing.map { it.delete_prefix("#{File.realpath('.')}/") }.join(', ')}"
      end
    end
  end
end

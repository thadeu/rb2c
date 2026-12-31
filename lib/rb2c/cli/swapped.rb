# frozen_string_literal: true

require 'rb2c/compiler/unit'
require 'rb2c/machine/outside'
require 'rb2c/tasks'

module RB2C
  class CLI
    # Runs the Ruby of the machine with methods in C, and makes no pack. The files stay as they are: Ruby gets the other
    # text of each one when it loads it, from swap.rb.
    module Swapped
      include Machine::Outside

      private

      # Gives the number of methods in C.
      def swap(files, folder)
        @unit = Compiler::Unit.new(files.map { File.realpath(it) }.uniq)
        paths = @unit.entries.keys.map(&:file).uniq
        return 0 if paths.empty?

        File.write("#{folder}/app.c", @unit.c_code)
        shared("#{folder}/rb2c_app", *headers, "#{folder}/app.c")

        paths.each_with_index { |path, index| File.binwrite("#{folder}/#{index}.rb", @unit.ruby_code(path)) }
        File.write("#{folder}/files", paths.join("\n"))

        @unit.entries.size
      end

      # The variables that make Ruby load swap.rb. Ract can be loaded, as in a pack.
      def swapped(folder)
        list = { 'RUBYLIB' => [before('RUBYLIB'), Tasks::RACT].compact.join(':') }
        return list unless File.file?("#{folder}/files")

        list.merge('RUBYOPT' => "#{before('RUBYOPT')} -r#{INSIDE}/swap.rb".strip, 'RB2C_SWAP' => folder)
      end

      # What the person has, also when rb2c is itself a pack.
      def before(name) = outside.fetch(name) { ENV.fetch(name, nil) }
    end
  end
end

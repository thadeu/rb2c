# frozen_string_literal: true

require 'rb2c/outside'
require 'rb2c/unit'

module RB2C
  # Runs the Ruby of the machine with methods in C, and makes no pack. The files stay as they are: Ruby gets the other
  # text of each one when it loads it, from swap.rb.
  module Swapped
    include Outside

    private

    # Gives the number of methods in C.
    def swap(files, folder)
      @unit = Unit.new(files.map { File.realpath(it) }.uniq)
      paths = @unit.entries.keys.map(&:file).uniq
      return 0 if paths.empty?

      File.write("#{folder}/app.c", @unit.c_code)
      shared("#{folder}/rb2c_app", *headers, "#{folder}/app.c")

      paths.each_with_index { |path, index| File.binwrite("#{folder}/#{index}.rb", @unit.ruby_code(path)) }
      File.write("#{folder}/files", paths.join("\n"))

      @unit.entries.size
    end

    # The variables that make Ruby load swap.rb.
    def swapped(folder)
      return {} unless File.file?("#{folder}/files")

      { 'RUBYOPT' => "#{outside.fetch('RUBYOPT') { ENV.fetch('RUBYOPT', nil) }} -r#{__dir__}/swap.rb".strip,
        'RB2C_SWAP' => folder, }
    end
  end
end

# frozen_string_literal: true

require 'rb2c/audit'
require 'rb2c/compiler/unit'
require 'rb2c/packer'
require 'rb2c/packer/contents'
require 'rb2c/tui/table'

module RB2C
  class CLI
    # Says which methods go to C, and why the others stay in Ruby. It only reads.
    class Check
      # With more methods than this, the ones that stay in Ruby are only counted.
      MANY = 40
      REASONS = 12
      SMALL = 'too small: it is in C only when other C calls it'

      # What audit asks to leave out is not of the app. A template of a generator ends in .rb too, and is not Ruby.
      def self.ruby_of(folder)
        Packer::Contents.new(folder).each.filter_map do |path, stat|
          next unless stat.file? && path.end_with?('.rb') && Audit::WEIGHT.none? { path.start_with?("#{it}/") }

          full = folder == '.' ? path : "#{folder.chomp('/')}/#{path}"
          full if Prism.parse_file_success?(full)
        end
      end

      # paths: files, and folders with all the Ruby that `rb2c build` would take.
      def initialize(paths, all: false)
        @unit = Compiler::Unit.new(paths.flat_map { File.directory?(it) ? Check.ruby_of(it) : [it] }.uniq)
        @all = all
      end

      def write(room)
        return 'there are no methods here' if methods.empty?

        [*tables(room).map { it.draw(room) }, summary].join("\n\n")
      end

      private

      def methods = @unit.program.methods
      def short? = @all || methods.size <= MANY

      def tables(room)
        ready, rest = methods.partition { @unit.entries.key?(it) }
        return [complete([*ready, *rest].map { row(it) }, room)] if short?

        found = TUI::Table.new(['Method in C', 'Where'], ready.map { row(it).first(2) }) if ready.any?

        [found, TUI::Table.new(['Methods', 'Why they stay in Ruby'], reasons(rest))].compact
      end

      # A narrow terminal has no place for the files.
      def complete(rows, room)
        table = TUI::Table.new(['Method', 'Where', 'Runs in', 'Why'], rows)

        return table if table.fits?(room)

        TUI::Table.new(['Method', 'Runs in', 'Why'], rows.map { |name, _, *rest| [name, *rest] })
      end

      def row(method)
        where = "#{method.file}:#{method.node.location.start_line}"

        [method.title, where, *(@unit.entries.key?(method) ? ['C', ''] : ['Ruby', why(method)])]
      end

      def why(method) = @unit.skipped.fetch(method, SMALL)

      def reasons(rest)
        counts = rest.map { why(it).gsub(/`[^`]*`/, '`...`') }.tally.sort_by { |_, count| -count }
        others = counts.drop(REASONS).sum(&:last)

        [*counts.first(REASONS).map(&:reverse), *([[others, 'other reasons']] if others.positive?)]
      end

      def summary
        text = "#{@unit.entries.size} of #{methods.size} methods go to C."

        short? ? text : "#{text} `--all` shows each one."
      end
    end
  end
end

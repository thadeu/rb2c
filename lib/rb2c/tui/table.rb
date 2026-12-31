# frozen_string_literal: true

module RB2C
  module TUI
    # A table for a terminal. When it is too wide, the last column goes to more lines.
    class Table
      LEAST = 24

      def initialize(head, rows)
        @rows = [head, *rows].map { |row| row.map(&:to_s) }
      end

      # Is there place for all of it, with the last column on more lines?
      def fits?(room) = border('┌┬┐', sizes(room)).size <= room

      def draw(room)
        sizes = sizes(room)
        head, *rows = @rows.map { |row| lines(row, sizes) }

        [border('┌┬┐', sizes), *head, border('├┼┤', sizes), *rows.flatten, border('└┴┘', sizes)].join("\n")
      end

      private

      def sizes(room)
        *first, last = @rows.transpose.map { |column| column.map(&:size).max }
        # Each column has a border and two spaces
        left = room - first.sum - ((first.size + 1) * 3) - 1

        [*first, last.clamp(0, [left, LEAST].max)]
      end

      def border(marks, sizes)
        left, middle, right = marks.chars

        "#{left}#{sizes.map { '─' * (it + 2) }.join(middle)}#{right}"
      end

      def lines(row, sizes)
        *first, last = row

        wrap(last, sizes.last).each_with_index.map do |part, index|
          cells = [*(index.zero? ? first : first.map { '' }), part]

          "│ #{cells.zip(sizes).map { |cell, size| cell.ljust(size) }.join(' │ ')} │"
        end
      end

      def wrap(text, size)
        return [text] if text.size <= size

        text.scan(/\S.{0,#{size - 1}}(?=\s|\z)|\S{1,#{size}}/)
      end
    end
  end
end

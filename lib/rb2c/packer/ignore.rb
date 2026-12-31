# frozen_string_literal: true

module RB2C
  class Packer
    # The lines of a `.rb2cignore`, with the rules of a `.gitignore`: the last line that matches wins, and `!` takes a
    # path back, but not from inside a folder that stays out.
    class Ignore
      FLAGS = File::FNM_DOTMATCH | File::FNM_PATHNAME

      Rule = Data.define(:line, :pattern, :back, :folder) do
        # `docs` is at any level, and `/docs` or `a/docs` only from the top.
        def self.read(line)
          text = line.sub(/(?<!\\) +\z/, '')
          back = text.start_with?('!')
          text = text.delete_prefix('!')
          folder = text.end_with?('/')
          text = text.chomp('/')

          pattern = text.include?('/') ? text.delete_prefix('/') : "**/#{text}"

          # At the end, git takes `**` as all that is inside, and fnmatch only as one level
          new(line:, pattern: pattern.sub(%r{/\*\*\z}, '/**/*'), back:, folder:)
        end

        def match?(path, folder) = (folder || !self.folder) && File.fnmatch(pattern, path, FLAGS)
      end

      def self.of(file) = new(File.file?(file) ? File.readlines(file, chomp: true) : [])

      attr_reader :rules, :used

      def initialize(lines)
        @rules = lines.reject { it.strip.empty? || it.start_with?('#') }.map { Rule.read(it) }
        @used = {}
      end

      # The folders above `path` have to be asked first, as Contents does.
      def hidden?(path, folder: false)
        found = @rules.select { it.match?(path, folder) }
        found.each { @used[it] = true }

        found.any? && !found.last.back
      end
    end
  end
end

# frozen_string_literal: true

require 'rb2c/packer/archive'
require 'rb2c/packer/ignore'

module RB2C
  class Packer
    # What of an app goes into its pack: all of it, without what `.rb2cignore` says, and what this build makes. The
    # packer and the audit both ask here, so they cannot disagree.
    class Contents
      FILE = '.rb2cignore'

      attr_reader :app, :ignore

      # made: paths of this build, such as the pack from the last time.
      # only: the files of a script, when it does not need the others.
      def initialize(app, made: [], only: nil)
        @app = app
        @ignore = Ignore.of("#{app}/#{FILE}")
        @made = made
        @only = only
      end

      # The path of each folder, file and link, and its File::Stat. A folder comes before what is in it.
      def each(part = nil, &)
        return to_enum(:each, part) unless block_given?

        Dir.children([@app, *part].join('/')).sort.each do |name|
          # Another build writes it now, and can take it away at any moment
          next if name.include?(Archive::UNREADY)

          path = [*part, name].join('/')
          stat = File.lstat("#{@app}/#{path}")
          next if out?(path, stat)

          yield path, stat
          each(path, &) if stat.directory?
        end
      end

      private

      # A socket or a pipe is of a program that runs now.
      def out?(path, stat)
        return true unless wanted?(path)
        return true if @ignore.hidden?(path, folder: stat.directory?)

        made?(path) || pack?(path, stat) || !(stat.file? || stat.directory? || stat.symlink?)
      end

      # What rb2c made before, with any name, is never a part of the app. RB2C_DATA can put its files there too.
      def pack?(path, stat)
        return Dir["#{@app}/#{path}/versions/*/preload.rb"].any? if stat.directory?

        stat.file? && stat.executable? && Archive.pack?("#{@app}/#{path}")
      end

      def wanted?(path) = @only.nil? || @only.any? { it == path || it.start_with?("#{path}/") }

      def made?(path) = @made.any? { File.identical?("#{@app}/#{path}", it) }
    end
  end
end

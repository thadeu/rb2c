# frozen_string_literal: true

require 'rb2c/error'
require 'rb2c/packer/requires'

module RB2C
  class Packer
    # What to build: the file that starts, and what goes with it. As in Go, the file can be in any folder, and the
    # Gemfile above it says where the app begins. Without a Gemfile, only the files that it requires go.
    class Script
      MAIN = 'main.rb'

      # root: the folder that has them all. name: the file that starts, as it is seen from there, or nil when the person
      # says what to run. reason: why all of the folder goes.
      attr_reader :root, :name, :reason

      # path: a file, or the folder of a main.rb. An app without one can be built too.
      def self.of(path)
        return new(path) unless File.directory?(path)

        main = "#{path}/#{MAIN}"
        return new(main) if File.file?(main)
        return new(nil, app: path) if File.file?("#{path}/Gemfile")

        name = Dir.children(path).select { it.end_with?('.rb') }.min || 'app.rb'
        raise Error, "there is no #{MAIN} here, and no Gemfile. Pass a file, as in: rb2c build #{name}"
      end

      # app: the folder of the Gemfile, when there is no main.
      def initialize(main, app: nil)
        @found = {}
        start_with(main) if main

        app = app ? File.realpath(app) : bundled
        @root = app || common(@found.keys.map { File.dirname(it) })
        @name = inside(@main) if main
        @reason = app ? 'it has a Gemfile' : @found.values.filter_map { it&.reason }.first

        check
      end

      # nil when all of the folder goes.
      def files = @reason ? nil : @found.keys.map { inside(it) }

      private

      def start_with(main)
        raise Error, "there is no file #{main}" unless File.file?(main)

        @main = File.realpath(main)
        follow(@main)
      end

      def follow(path)
        return if @found.key?(path)

        @found[path] = path.end_with?('.so', '.bundle') ? nil : Requires.new(path)
        @found[path]&.files&.each { follow(it) }
      end

      # The first folder with a Gemfile, from the script to the top. The one of the home is of no app.
      def bundled
        folder = File.dirname(@main)

        until File.file?("#{folder}/Gemfile")
          folder = File.dirname(folder)
          return if home?(folder)
        end

        folder
      end

      def check
        all = @reason && home?(@root)
        raise Error, "#{@reason}, so all of #{@root} would go in. Move the script to its own folder" if all

        other = @found.keys.find { !it.start_with?(@root) }
        raise Error, "#{other} is outside of #{@root}, the folder of the Gemfile" if other
      end

      # In Docker, RB2C_HOME is the home of the person, and HOME the one of the container.
      def home?(folder) = ['/', *ENV.values_at('HOME', 'RB2C_HOME')].include?(folder)

      def inside(path) = path.delete_prefix(@root).delete_prefix('/')

      def common(folders)
        folders.reduce do |one, other|
          one = File.dirname(one) until one == '/' || "#{other}/".start_with?("#{one}/")
          one
        end
      end
    end
  end
end

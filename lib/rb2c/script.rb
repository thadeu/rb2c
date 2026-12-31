# frozen_string_literal: true

require 'rb2c/requires'

module RB2C
  # One file to build, and what has to go with it: the files that it requires, or all of its folder when it needs that.
  class Script
    # root: the folder that has them all. name: the file, as it is seen from there. reason: why all of the folder goes.
    attr_reader :root, :name, :reason

    def initialize(main)
      raise Error, "there is no file #{main}" unless File.file?(main)

      @main = File.realpath(main)
      @found = {}
      follow(@main)

      @root = common(@found.keys.map { File.dirname(it) })
      @name = inside(@main)
      @reason = File.file?("#{@root}/Gemfile") ? 'it has a Gemfile' : @found.values.filter_map { it&.reason }.first

      raise Error, "#{@reason}, so all of #{@root} would go in. Move the script to its own folder" if @reason && home?
    end

    # nil when all of the folder goes.
    def files = @reason ? nil : @found.keys.map { inside(it) }

    private

    def follow(path)
      return if @found.key?(path)

      @found[path] = path.end_with?('.so') ? nil : Requires.new(path)
      @found[path]&.files&.each { follow(it) }
    end

    # In Docker, RB2C_HOME is the home of the person, and HOME the one of the container.
    def home? = ['/', *ENV.values_at('HOME', 'RB2C_HOME')].include?(@root)

    def inside(path) = path.delete_prefix(@root).delete_prefix('/')

    def common(folders)
      folders.reduce do |one, other|
        one = File.dirname(one) until one == '/' || "#{other}/".start_with?("#{one}/")
        one
      end
    end
  end
end

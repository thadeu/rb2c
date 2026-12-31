# frozen_string_literal: true

require 'rb2c/requires'

module RB2C
  # One file to build, and what has to go with it: the files that it requires, or all of its folder when it needs that.
  class Script
    # root: the folder that has them all. name: the file, as it is seen from there. reason: why all of the folder goes.
    attr_reader :root, :name, :reason

    USUAL = ['main.rb', 'app.rb'].freeze

    # The script of a folder, when nobody says which one. A web app has none: it has a command.
    def self.of(folder)
      return if File.file?("#{folder}/config.ru")

      names = Dir.children(folder).select { it.end_with?('.rb') && File.file?("#{folder}/#{it}") }.sort
      found = USUAL.find { names.include?(it) } || (names.first if names.one?)
      return File.join(*(folder unless folder == '.'), found) if found
      raise Error, "which one? #{names.first(3).map { "rb2c build #{it}" }.join(', or ')}" if names.any?

      raise Error, 'there is no app here: no config.ru, and no .rb file. For a tool, pass --command exe/tool'
    end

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

      @found[path] = path.end_with?('.so', '.bundle') ? nil : Requires.new(path)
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

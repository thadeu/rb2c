# frozen_string_literal: true

require 'fileutils'

module RB2C
  # The folders that the app writes, as the volumes of Docker. They are not in the pack: each one is a link to DATA, so
  # a new version finds them.
  class Volumes
    attr_reader :paths

    def initialize(app, paths)
      @paths = paths.map { it.delete_prefix('./').chomp('/') }.uniq

      @paths.each do |path|
        why = wrong(path, "#{app}/#{path}")

        raise Error, "the volume #{path}: #{why}" if why
      end
    end

    # Every folder to make when it starts, from the outside to the inside.
    def folders
      @paths.flat_map do |path|
        parts = path.split('/')

        parts.each_index.map { |last| parts[0..last].join('/') }
      end.uniq
    end

    # app/ is in DATA/versions/ID.
    def link(app)
      (@paths - inside).each do |path|
        FileUtils.mkdir_p(File.dirname("#{app}/#{path}"))
        File.symlink("#{'../' * (path.count('/') + 3)}#{path}", "#{app}/#{path}")
      end
    end

    private

    def wrong(path, full)
      parts = path.split('/')

      if parts.empty? || parts.intersect?(['', '.', '..']) then 'pass a folder of the app, as in public/uploads'
      elsif path.include?(':') then 'pass only the folder of the app. It is next to the file that you make'
      elsif parts.first == 'versions' then 'rb2c has its own files there'
      elsif File.file?(full) then 'this is a file, and only a folder can stay'
      end
    end

    def inside = @paths.select { |path| @paths.any? { path.start_with?("#{it}/") } }
  end
end

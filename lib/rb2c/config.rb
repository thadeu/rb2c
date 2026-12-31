# frozen_string_literal: true

require 'rb2c/volumes'

module RB2C
  # The file `.rb2c` of an app: what it runs, and the folders that it writes. Each framework has its own, so rb2c does
  # not guess. It has no variables and no secrets, so it goes to git.
  class Config
    FILE = '.rb2c'
    KEYS = ['command', 'volumes'].freeze

    MISSING = <<~TEXT.chomp.freeze
      this app has a config.ru, so say what it runs. Write a file .rb2c, and keep it in git:

        command: puma                # or bin/rails server
        volumes: [storage, log, tmp] # the folders that it writes, as the one of a database

      Or say it without the file: --command puma --volume storage
    TEXT

    # command: a list of words, or nil. volumes: a list, that can be empty.
    attr_reader :command, :volumes

    def initialize(folder)
      @path = "#{folder}/#{FILE}"
      list = File.file?(@path) ? read : {}

      @command = words(list['command'])
      @volumes = Volumes.new(folder, folders(list['volumes'])).paths
    end

    # What the person writes comes first. A folder more is one more.
    def fill(options)
      options.merge(command: options[:command] || command, volumes: volumes | options[:volumes])
    end

    private

    def read
      require 'yaml'

      list = YAML.safe_load_file(@path) || {}
      stop('write it as `command: puma`') unless list.is_a?(Hash)

      other = (list.keys - KEYS).first
      stop("it has `command` and `volumes`, and not `#{other}`. Variables come from outside, or from --env") if other

      list
    rescue Psych::Exception => e
      stop(e.message.delete_prefix("(#{@path}): "))
    end

    def words(text)
      stop('`command` is one line, as in `command: puma`') unless text.nil? || text.is_a?(String)

      text.split if text && !text.strip.empty?
    end

    def folders(list)
      list = [*list]
      stop('`volumes` is a list of folders, as in `volumes: [storage]`') unless list.all?(String)

      list
    end

    def stop(why) = raise(Error, "#{FILE}: #{why}")
  end
end

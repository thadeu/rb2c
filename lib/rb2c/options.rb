# frozen_string_literal: true

require 'optparse'
require 'rb2c/config'
require 'shellwords'

module RB2C
  # What comes after the name of a command.
  module Options
    # Options of `go build` that say nothing here. The parser would read `-ldflags` as `-l dflags`.
    GO = ['a', 'n', 'p', 'race', 'msan', 'asan', 'cover', 'ldflags', 'gcflags', 'asmflags', 'tags', 'trimpath', 'mod',
          'modfile', 'overlay', 'buildmode', 'buildvcs', 'installsuffix', 'pgo', 'work',].freeze

    private

    def flags = Shellwords.split(ENV.fetch('RB2CFLAGS', ''))

    # own: how many of the arguments are for rb2c. The others are for the program of `rb2c run`.
    def options(args, own = args.size)
      options = { libraries: [], gems: [], volumes: [], env: {} }

      parser = OptionParser.new do |one|
        one.require_exact = true
        one.on('-o', '--output FILE') { options[:output] = it }
        one.on('--command TEXT') { options[:command] = it.split }
        switches(one, options)
        many(one, options)
      end

      no_go(args, own)
      yield parser

      options
    end

    def switches(parser, options)
      ['static', 'trim', 'docker', 'fix'].each { |name| parser.on("--#{name}") { options[name.to_sym] = true } }

      parser.on('-v', '--verbose') { @verbose = true }
      parser.on('-x') { ENV['RB2C_SHOW'] = '1' }
    end

    # Takes --platform out of the arguments: a list, or `all`, for all that this machine can make.
    def platforms(args)
      names = []

      while (place = args.index { it.match?(/\A--platform(=|\z)/) })
        value = args.delete_at(place)[/=(.*)/, 1] || args.delete_at(place)
        raise Error, '--platform needs `all`, or a list as linux/amd64,linux/arm64' if value.to_s.empty?

        names.concat(value.split(','))
      end

      names.uniq
    end

    # With what the app says in its `.rb2c`. A script has none.
    def configure(options, main) = File.directory?(main) ? Config.new(main).fill(options) : options

    # The first time in an app, `audit --fix` runs by itself. An app has a Gemfile or a config.ru.
    def prepare(path, volumes = [])
      folder = File.directory?(path) ? path : File.dirname(path)
      added = Audit.new(folder, volumes:).first_fix
      return if added.empty?

      more = " and #{added.size - 3} more" if added.size > 3
      warn "wrote .rb2cignore: #{added.first(3).join(', ')}#{more} stay out of the file"
    end

    # `-s -w` takes away what rb2c never puts there, so the line of a Makefile can stay as it is.
    def no_go(args, size)
      own = args.shift(size).grep_v(/\A--?ldflags=(\s*-[sw])+\s*\z/)
      args.unshift(*own)
      wrong = own.find { it.match?(/\A--?(#{GO.join('|')})(=|\z)/) }

      raise Error, "#{wrong[/[^=]+/]} is of Go, and rb2c has nothing like it. See `rb2c help build`" if wrong
    end

    # The ones that can come more than once.
    def many(parser, options)
      parser.on('--gem NAME') { options[:gems] << it }
      parser.on('--lib NAME') { options[:libraries] << it }
      parser.on('--volume FOLDER') { options[:volumes] << it }
      parser.on('--env KEY=VALUE') { options[:env].store(*variable(it)) }
    end

    def variable(text)
      key, value = text.split('=', 2)
      raise Error, "--env #{key} is for the file that you make: ./NAME --env #{key}" if File.file?(text)
      raise Error, "--env #{key}: write it as KEY=value, in one line" unless text.match?(/\A[A-Za-z_]\w*=.{0,2000}\z/)

      [key, value]
    end
  end
end

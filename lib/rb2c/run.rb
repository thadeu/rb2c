# frozen_string_literal: true

require 'English'
require 'rb2c/check'
require 'rb2c/env_file'
require 'rb2c/options'
require 'rb2c/screen'
require 'rb2c/script'
require 'rb2c/swapped'
require 'tmpdir'

module RB2C
  # `rb2c run`: a script or an app with its methods in C, as `go run`. It is for the time when you write the code, so it
  # makes no pack: that would open and take away 50,000 files each time.
  class Run
    include Options
    include Swapped

    def start(args)
      main, *args = own([*flags, *args])
      command = program(main || '.', args)

      Dir.mktmpdir do |folder|
        Screen.spin('ruby to C', show: !@verbose) { swap([*@files, *gem_files], folder) }
        warn "  in C: #{@unit.entries.keys.map(&:title).join(', ')}" if @verbose

        give_way(variables.merge(swapped(folder)), command)
      end

      exit($CHILD_STATUS.exitstatus || 1)
    end

    private

    # Takes the options of rb2c out. They come before the script or the folder.
    def own(args)
      variables_of(args)
      @options = options(args, args.index { File.exist?(it) } || args.size) { it.order!(args) }
      raise Error, 'run makes no file. For one: rb2c build -o NAME' if @options[:output]

      args
    end

    # `--env .env`, as the file of `rb2c build` has it.
    def variables_of(args)
      place = args.index { File.exist?(it) || it == '--env' }
      return unless place && args[place] == '--env' && File.file?(args[place + 1].to_s)

      _, path = args.slice!(place, 2)
      EnvFile.load(path)
    rescue EnvFile::Wrong => e
      raise Error, "--env: #{e.message}"
    end

    # The program gets the Ctrl-C, and says how it ends.
    def give_way(variables, command)
      trap('INT') { nil }

      system(outside.merge(variables), *command)
    end

    # Finds the code, and gives the command.
    def program(main, args)
      @options = configure(@options, main)
      return script(main, args) unless File.directory?(main)

      found = Script.of(main) unless @options[:command]

      found ? script(found, args) : app(main, args)
    end

    # What is not in first.rb is the same as `ruby main.rb`.
    def script(main, args)
      script = Script.new(main)
      @root = script.root
      @files = script.files&.grep(/\.rb\z/)&.map { "#{@root}/#{it}" } || Check.ruby_of(@root)
      @files |= [File.realpath(main)]

      [*bundler, 'ruby', "#{__dir__}/first.rb", File.expand_path(main), *args]
    end

    # As in a pack, the first argument of a web app is a command.
    def app(folder, args)
      @root = File.realpath(folder)
      web = File.file?("#{@root}/config.ru")
      name, *rest = web && args.any? ? args : [*@options[:command], *args]
      raise Error, Config::MISSING unless name
      raise Error, "#{name} is not a command. The options of rb2c come before the folder" if name.start_with?('-')

      @files = Check.ruby_of(@root)
      Dir.chdir(@root)

      [*bundler, *place(name), *rest]
    end

    # A command of the app, or of a gem.
    def place(name)
      file = [name, "bin/#{name}"].find { File.file?(it) } or return [name]
      first = File.open(file, 'rb') { it.gets.to_s }

      first.start_with?('#!') && !first.include?('ruby') ? [File.expand_path(file)] : ['ruby', file]
    end

    # As in a pack. Two JITs at the same time are an error of Ruby.
    def yjit?
      ENV.values_at('RUBY_YJIT_ENABLE', 'RUBY_ZJIT_ENABLE').none? && !ENV['RUBYOPT'].to_s.include?('jit')
    end

    def bundler = File.file?("#{@root}/Gemfile") ? ['bundle', 'exec'] : []

    def gem_files
      return [] if @options[:gems].empty?

      gems = look_at(@root)[:gems]

      @options[:gems].flat_map do |name|
        gem = gems.find { it[:gem] == name } or raise Error, "--gem #{name}: it is not in the Gemfile"

        Dir["#{gem[:dir]}/lib/**/*.rb"].select { Prism.parse_file_success?(it) }
      end
    end

    def variables
      list = @options[:env].reject { |name, _| ENV.key?(name) }
      list['BUNDLE_GEMFILE'] = "#{@root}/Gemfile" if bundler.any?
      list['RUBY_YJIT_ENABLE'] = '1' if yjit?
      list['RUBY_MAX_CPU'] = ENV['RB2CMAXPROCS'] if ENV['RB2CMAXPROCS']

      list
    end
  end
end

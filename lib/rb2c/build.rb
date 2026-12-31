# frozen_string_literal: true

require 'English'
require 'fileutils'
require 'rb2c'
require 'rb2c/options'
require 'rb2c/platforms'
require 'rb2c/screen'
require 'tmpdir'

module RB2C
  # `rb2c build`, `run` and `ext`: they make a file, and say what is in it.
  class Build
    include Options

    def build(*args)
      args = [*flags, *args]
      names = platforms(args)
      @given = args - ['--docker']
      options = options(args) { it.parse!(args) }
      @docker = options.delete(:docker)
      prepare(args.first || '.')

      names.empty? ? one(options, args) : together(names, options, args)
    end

    # What comes after the name of the script is for the script.
    def start(*args)
      args = [*flags, *args]
      options = options(args) { it.order!(args) }
      main = args.shift || '.'

      Dir.mktmpdir do |folder|
        file = "#{folder}/#{File.basename(File.expand_path(main), '.rb')}"
        make(options.merge(output: file), main)

        # The program gets the Ctrl-C, and says how it ends
        trap('INT') { nil }
        system({ 'RB2C_DATA' => "#{folder}/data" }, file, *args)
      end

      exit($CHILD_STATUS.exitstatus || 1)
    end

    def extension(main, folder)
      builder = Builder.new(main, File.expand_path(folder))
      builder.extension

      steps(builder)
      puts "#{folder}: #{in_c(builder)}, in #{seconds(builder)}"
    end

    private

    def one(options, args)
      target = @docker ? Target.asked('linux') : Target.asked
      text = job(target, options, args).call
      puts text if text
      return if target.os == Target.here.os

      puts Screen.paint('  It is for Linux, and does not run here', :gray)
    end

    def together(names, options, args)
      @many = true
      platforms = Platforms.new(names, docker: @docker)

      platforms.build(options, args, loud: @verbose) { |target, more| job(target, more, args) }
    end

    # The build of one target, that did not start yet. What cannot work stops here.
    def job(target, options, args)
      return -> { make(options, *args) } if target.here? && !@docker

      app = args.first || '.'
      app = File.dirname(app) unless File.directory?(app)
      linux = Docker.new(target, app, [*args, *options[:output]])

      given = options[:output] ? [*@given, '-o', options[:output]] : @given

      -> { in_docker(linux, target, given) }
    end

    def in_docker(docker, target, given)
      output = Screen.spin("#{target}, in Docker", show: ball?) { docker.build(given, loud: @verbose) }

      output&.sub(/^(?=\S+: #{target})/) { Screen.done('') }
    end

    # Gives what it says at the end. RB2C_KEEP=folder keeps what goes to the compiler, or into the pack.
    def make(options, main = '.', name = nil)
      output = place(options.delete(:output) || name, File.basename(File.expand_path(main), '.rb'))
      main = pick(main, options)

      Dir.mktmpdir do |folder|
        folder = ENV['RB2C_KEEP'] || folder

        builder = Screen.spin('start', show: ball?) { choose(main, folder, output, options) }
        File.chown(*ENV['RB2C_OWNER'].split(':').map(&:to_i), output) if ENV['RB2C_OWNER']

        done(output, builder)
      end
    end

    # With many targets, there is one ball for all of them.
    def ball? = !@verbose && !@many

    def choose(main, folder, output, options)
      return pack(main, folder, output, options) if File.directory?(main)

      options[:static] ? static(main, folder, output) : script(main, folder, output, options)
    end

    # A folder that is there gets the file, as with `go build -o bin/`.
    def place(asked, usual)
      output = asked && (asked.end_with?('/') || File.directory?(asked)) ? File.join(asked, usual) : asked || usual
      raise Error, "#{output} is a folder: give the file another name with -o" if File.directory?(output)

      FileUtils.mkdir_p(File.dirname(output))

      output
    end

    # The script of a folder, or what the person said.
    def pick(main, options)
      return main if options[:command] || !File.directory?(main)

      script = Script.of(main) or return main
      tell("runs: #{script}")

      script
    end

    def script(main, folder, output, options)
      raise Error, '--command is for a folder' if options[:command]

      script = Script.new(main)
      pack(script.root, folder, output, options.merge(script:))
    end

    def static(main, folder, output)
      builder = Builder.new(main, folder)
      builder.binary(File.expand_path(output))

      builder
    end

    def pack(main, folder, output, options)
      script = options[:script]
      packer = Packer.new(main, folder, **options.except(:fix, :static))
      packer.pack(File.expand_path(output))

      inside(main, script)
      tell("made for macOS #{packer.oldest}: an older one may not run it") if packer.oldest

      packer
    end

    def inside(main, script)
      return tell("inside: #{script.files.join(' ')}") if script&.files

      tell("inside: all of #{main}#{", because #{script.reason}" if script}")
    end

    # One line. The rest is for --verbose.
    def done(output, builder)
      steps(builder)

      size = format('%.1f MB', File.size(output) / 1e6)
      line = Screen.done("#{output}: #{Target.here}, #{size}, #{in_c(builder)}, in #{seconds(builder)}")
      return line if builder.is_a?(Builder) || builder.secrets.empty?

      "#{line}\n  secrets inside: #{builder.secrets.join(', ')}. `rb2c audit --fix` leaves them out"
    end

    def steps(builder)
      builder.times.each { |name, time| tell(format('%-15<name>s %6.0<time>f ms', name:, time: time * 1000)) }
      tell("in C: #{builder.unit.entries.keys.map(&:title).join(', ')}") if builder.unit.entries.any?
    end

    def tell(text)
      warn "  #{text}" if @verbose
    end

    def seconds(builder) = format('%.1f s', builder.times.values.sum)

    def in_c(builder)
      size = builder.unit.entries.size

      "#{size} #{size == 1 ? 'method' : 'methods'} in C"
    end
  end
end

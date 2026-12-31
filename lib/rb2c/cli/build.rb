# frozen_string_literal: true

require 'fileutils'
require 'rb2c'
require 'rb2c/cli/options'
require 'rb2c/machine/platforms'
require 'rb2c/tui/screen'
require 'tmpdir'

module RB2C
  class CLI
    # `rb2c build` and `ext`: they make a file, and say what is in it.
    class Build
      include Options

      def initialize
        @start = now
      end

      def build(*args)
        args = [*flags, *args]
        names = platforms(args)
        @given = args - ['--docker']
        options = options(args) { it.parse!(args) }
        @docker = options.delete(:docker)
        @script = Packer::Script.of(args.first || '.')
        prepare(@script.root) unless options[:static]

        names.empty? ? one(options, args) : together(names, options, args)
      end

      def extension(main, folder)
        builder = Builder.new(main, File.expand_path(folder))
        builder.extension

        steps(builder)
        puts "#{folder}: #{in_c(builder)}, in #{seconds}"
      end

      private

      def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)

      def one(options, args)
        target = @docker ? Machine::Target.asked('linux') : Machine::Target.asked
        text = job(target, options, args).call
        puts text if text
        return if target.os == Machine::Target.here.os

        puts TUI::Screen.paint('  It is for Linux, and does not run here', :gray)
      end

      def together(names, options, args)
        @many = true
        platforms = Machine::Platforms.new(names, docker: @docker)

        platforms.build(options, args, loud: @verbose) { |target, more| job(target, more, args) }
      end

      # The build of one target, that did not start yet. What cannot work stops here.
      def job(target, options, args)
        return -> { make(options, *args) } if target.here? && !@docker

        linux = Machine::Docker.new(target, @script.root, [*args, *options[:output]])

        given = options[:output] ? [*@given, '-o', options[:output]] : @given

        -> { in_docker(linux, target, given) }
      end

      def in_docker(docker, target, given)
        output = TUI::Screen.spin("#{target}, in Docker", show: ball?) { docker.build(given, loud: @verbose) }

        output&.sub(/^(?=\S+: #{target})/) { TUI::Screen.done('') }
      end

      # Gives what it says at the end. RB2C_KEEP=folder keeps what goes to the compiler, or into the pack.
      def make(options, main = '.', name = nil)
        output = place(options.delete(:output) || name, File.basename(File.expand_path(main), '.rb'))

        Dir.mktmpdir do |folder|
          folder = ENV['RB2C_KEEP'] || folder

          builder = TUI::Screen.spin('start', show: ball?) { choose(folder, output, options) }
          File.chown(*ENV['RB2C_OWNER'].split(':').map(&:to_i), output) if ENV['RB2C_OWNER']

          done(output, builder)
        end
      end

      # With many targets, there is one ball for all of them.
      def ball? = !@verbose && !@many

      def choose(folder, output, options)
        options[:static] ? static(folder, output) : pack(folder, output, options)
      end

      # A folder that is there gets the file, as with `go build -o bin/`.
      def place(asked, usual)
        output = asked && (asked.end_with?('/') || File.directory?(asked)) ? File.join(asked, usual) : asked || usual
        raise Error, "#{output} is a folder: give the file another name with -o" if File.directory?(output)

        FileUtils.mkdir_p(File.dirname(output))

        output
      end

      def static(folder, output)
        raise Error, "--static needs a #{Packer::Script::MAIN}, or the name of a file" unless @script.name

        builder = Builder.new("#{@script.root}/#{@script.name}", folder)
        builder.binary(File.expand_path(output))

        builder
      end

      def pack(folder, output, options)
        packer = Packer.new(@script, folder, **options.except(:fix, :static))
        packer.pack(File.expand_path(output))

        inside(output)
        tell("made for macOS #{packer.oldest}: an older one may not run it") if packer.oldest

        packer
      end

      def inside(output)
        tell("runs: #{@script.name || "what comes after its name, as in #{File.basename(output)} bin/server"}")
        return tell("inside: #{@script.files.join(' ')}") if @script.files

        tell("inside: all of #{@script.root}, because #{@script.reason}")
      end

      # One line. The rest is for --verbose.
      def done(output, builder)
        steps(builder)

        size = format('%.1f MB', File.size(output) / 1e6)
        line = TUI::Screen.done("#{output}: #{Machine::Target.here}, #{size}, #{in_c(builder)}, in #{seconds}")
        return line if builder.is_a?(Builder)

        wrong = { 'secrets inside' => builder.secrets, 'inside, and not needed to run' => builder.extra }
        lines = wrong.filter_map { |what, paths| "  #{what}: #{paths.join(', ')}" if paths.any? }
        lines << '  `rb2c audit --fix` leaves them out' if lines.any?

        [line, *lines].join("\n")
      end

      def steps(builder)
        builder.times.each { |name, time| tell(format('%-15<name>s %6.0<time>f ms', name:, time: time * 1000)) }
        tell("in C: #{builder.unit.entries.keys.map(&:title).join(', ')}") if builder.unit.entries.any?
      end

      def tell(text)
        warn "  #{text}" if @verbose
      end

      # Some steps run at the same time, so it is not their sum
      def seconds = format('%.1f s', now - @start)

      def in_c(builder)
        size = builder.unit.entries.size

        "#{size} #{size == 1 ? 'method' : 'methods'} in C"
      end
    end
  end
end

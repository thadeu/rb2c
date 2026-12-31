# frozen_string_literal: true

require 'fileutils'
require 'io/console'
require 'optparse'
require 'rb2c'
require 'tmpdir'

module RB2C
  # The commands of `rb2c`.
  class CLI
    HELP = <<~TEXT
      rb2c build                  one file from the app of this folder, such as a Rails app, with the name of the folder
      rb2c build folder [app]     the same for another folder, or with another name: rb2c build . shop
      rb2c build main.rb [app]    one file with the script, what it requires, its gems and Ruby
        --static                  smaller and starts faster, with no gems, OpenSSL, YAML and YJIT
        --command exe/tool        what it runs, instead of bin/rails server
        --gem chunky_png          a gem of the Gemfile that also goes to C
        --lib libvips.so.42       a library that a gem opens by itself
        --keep public/uploads     a folder that the app writes, to stay between versions
        --env KEY=value           a variable, for when the machine has none
      rb2c audit [folder]         what is wrong with the app of this folder, before the build
        --fix                     writes .rb2cignore, and nothing else
      rb2c ext app.rb folder      an extension for this Ruby: ruby folder/main.rb
      rb2c check [files]          which methods go to C, and why the others stay in Ruby. With no files, all of this folder
        --all                     each method, also when there are many
      rb2c c files...             prints the C
      rb2c version
    TEXT

    COMMANDS = { 'build' => :build, 'audit' => :audit, 'ext' => :extension,
                 'check' => :check, 'c' => :print_c, }.freeze

    def initialize(args)
      @command, *@args = args
    end

    def run
      return puts VERSION if ['version', '--version', '-v'].include?(@command)
      return puts HELP if [nil, 'help', '--help', '-h'].include?(@command)

      name = COMMANDS[@command] or abort "rb2c: there is no command `#{@command}`\n\n#{HELP}"
      send(name, *@args)
    rescue Error, ArgumentError, OptionParser::ParseError, Errno::ENOENT, Errno::EACCES => e
      abort "rb2c: #{e.message}"
    end

    private

    def print_c(*files)
      raise Error, 'pass at least one file' if files.empty?

      puts Unit.new(files).c_code
    end

    # RB2C_KEEP=folder keeps what goes to the compiler, or into the pack.
    def build(*args)
      options = options(args)
      main, output = args
      main ||= '.'
      output ||= File.basename(File.expand_path(main), '.rb')
      raise Error, "#{output} is a folder: pass another name for the binary" if File.directory?(output)

      FileUtils.mkdir_p(File.dirname(output))

      Dir.mktmpdir do |folder|
        folder = ENV['RB2C_KEEP'] || folder

        next pack(main, folder, output, options) if File.directory?(main)

        options.delete(:static) ? static(main, folder, output) : script(main, folder, output, options)
      end
    end

    def options(args)
      options = { libraries: [], gems: [], keep: [], env: {} }

      OptionParser.new do |parser|
        parser.on('--command TEXT') { options[:command] = it.split }
        parser.on('--static') { options[:static] = true }
        parser.on('--fix') { options[:fix] = true }
        many(parser, options)
      end.parse!(args)

      options
    end

    # The ones that can come more than once.
    def many(parser, options)
      parser.on('--gem NAME') { options[:gems] << it }
      parser.on('--lib NAME') { options[:libraries] << it }
      parser.on('--keep FOLDER') { options[:keep] << it }
      parser.on('--env KEY=VALUE') { options[:env].store(*variable(it)) }
    end

    def variable(text)
      key, value = text.split('=', 2)
      raise Error, "--env #{key}: write it as KEY=value, in one line" unless text.match?(/\A[A-Za-z_]\w*=.{0,2000}\z/)

      [key, value]
    end

    def audit(*args)
      options = options(args)
      audit = Audit.new(args.first || '.', **options.slice(:command, :keep))
      found = audit.findings

      added = options[:fix] ? audit.fix(found) : []
      puts "added to .rb2cignore: #{added.join(' ')}" if added.any?
      found = audit.findings if added.any?

      show(found, options[:fix])
    end

    def show(found, fixed)
      tips, problems = found.partition(&:tip)

      problems.each { puts "  #{it.line ? 'fix' : 'you'}  #{it.path}: #{it.why}" }
      tips.each { puts "  tip  #{it.path}: #{it.why}" }
      return puts('no problems') if problems.empty?

      puts '`rb2c audit --fix` writes the ones with `fix` in .rb2cignore' if problems.any?(&:line) && !fixed
      exit 1
    end

    def script(main, folder, output, options)
      raise Error, '--command is for a folder' if options[:command]

      script = Script.new(main)
      pack(script.root, folder, output, options.merge(script:))
    end

    def static(main, folder, output)
      builder = Builder.new(main, folder)
      builder.binary(File.expand_path(output))

      summary(builder)
    end

    def pack(main, folder, output, options)
      script = options[:script]
      packer = Packer.new(main, folder, **options.except(:fix, :static))
      packer.pack(File.expand_path(output))

      summary(packer)
      { secrets: packer.secrets, 'other packs': packer.packs }.each do |what, paths|
        puts "  #{what} inside: #{paths.join(', ')}" if paths.any?
      end
      inside(main, script)
      puts format('  %<name>s: %<size>.1f MB', name: output, size: File.size(output) / 1e6)
    end

    def inside(main, script)
      return puts "  inside: #{script.files.join(' ')}" if script&.files

      puts "  inside: all of #{main}, because #{script.reason}" if script
      puts '  there is no .rb2cignore: see `rb2c audit`' unless File.file?("#{main}/#{Contents::FILE}")
    end

    def extension(main, folder)
      builder = Builder.new(main, File.expand_path(folder))
      builder.extension

      summary(builder)
    end

    def summary(builder)
      times = builder.times.merge('total' => builder.times.values.sum)
      names = builder.unit.entries.keys.map(&:title)

      times.each { |name, time| puts format('  %-15<name>s %6.0<time>f ms', name:, time: time * 1000) }
      puts "  in C: #{names.empty? ? 'nothing' : names.join(', ')}"
    end

    def check(*paths)
      all = paths.delete('--all')
      wrong = paths.find { it.start_with?('-') }
      raise Error, "check has no option #{wrong}. It has --all" if wrong

      puts Check.new(paths.empty? ? ['.'] : paths, all:).write(room)
    end

    # How wide the terminal is. In Docker on a Mac there is no terminal, and COLUMNS says it.
    def room
      return $stdout.winsize.last if $stdout.tty? && $stdout.winsize.last.positive?

      Integer(ENV['COLUMNS'] || 120, exception: false) || 120
    end
  end
end

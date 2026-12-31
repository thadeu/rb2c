# frozen_string_literal: true

require 'io/console'
require 'rb2c'
require 'rb2c/cli/build'
require 'rb2c/cli/options'
require 'rb2c/cli/run'
require 'rb2c/cli/test'
require 'rb2c/tui/help'

module RB2C
  # The commands of `rb2c`.
  class CLI
    include Options

    COMMANDS = { 'build' => :build, 'run' => :start, 'test' => :test, 'check' => :check, 'audit' => :audit,
                 'ext' => :extension, 'c' => :print_c, 'env' => :variables, 'tool' => :tool, }.freeze

    def initialize(args)
      @command, *@args = args
    end

    def run
      return version if ['version', '--version', '-v'].include?(@command)
      return puts TUI::Help.of(@args.first) if [nil, 'help', '--help', '-h'].include?(@command)

      name = COMMANDS[@command] or raise Error, "there is no command `#{@command}`. #{near || 'See `rb2c help`'}"
      return puts TUI::Help.of(@command) if help?

      go_to_folder
      send(name, *@args)
    rescue Error, ArgumentError, OptionParser::ParseError, Errno::ENOENT, Errno::EACCES => e
      abort "rb2c: #{e.message}"
    end

    private

    def version = puts(['rb2c version', VERSION, *("(#{COMMIT})" if COMMIT), Machine::Target.here].join(' '))

    # After a script or a test, --help is for them.
    def help?
      asked = ['run', 'test'].include?(@command) ? @args.first(1) : @args

      asked.intersect?(['--help', '-h'])
    end

    def near
      word = DidYouMean::SpellChecker.new(dictionary: COMMANDS.keys).correct(@command).first if defined?(DidYouMean)

      "Is it `#{word}`?" if word
    end

    def go_to_folder
      return unless @args.first == '-C'

      raise Error, '-C needs a folder' unless @args[1]

      Dir.chdir(@args[1])
      @args.shift(2)
    end

    def build(*) = Build.new.build(*)

    def start(*args) = Run.new.start(args)

    def extension(*) = Build.new.extension(*)

    def test(*args) = Test.new.start(args)

    def print_c(*files)
      raise Error, 'pass at least one file' if files.empty?

      puts Compiler::Unit.new(files).c_code
    end

    def audit(*args)
      options = options(args) { it.parse!(args) }
      prepare(args.first || '.')
      audit = Audit.new(args.first || '.')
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
      return puts(TUI::Screen.done('no problems')) if problems.empty?

      puts '`rb2c audit --fix` writes the ones with `fix` in .rb2cignore' if problems.any?(&:line) && !fixed
      exit 1
    end

    def check(*paths)
      all = paths.delete('--all')
      wrong = paths.find { it.start_with?('-') }
      raise Error, "check has no option #{wrong}. It has --all" if wrong

      paths.empty? ? prepare('.') : paths.each { prepare(it) }
      puts Check.new(paths.empty? ? ['.'] : paths, all:).write(room)
    end

    def tool(*words)
      raise Error, 'the only tool is `rb2c tool dist list`' unless words == ['dist', 'list']

      puts Machine::TARGETS
    end

    def variables(*names)
      here = Machine::Target.here
      target = Machine::Target.asked
      all = { 'RB2CARCH' => target.arch, 'RB2CFLAGS' => ENV.fetch('RB2CFLAGS', ''), 'RB2CHOSTARCH' => here.arch,
              'RB2CHOSTOS' => here.os, 'RB2COS' => target.os, 'RB2CVERSION' => VERSION, }
      return all.each { |name, value| puts "#{name}='#{value}'" } if names.empty?

      names.each { puts all.fetch(it, '') }
    end

    # How wide the terminal is.
    def room
      return $stdout.winsize.last if $stdout.tty? && $stdout.winsize.last.positive?

      Integer(ENV['COLUMNS'] || 120, exception: false) || 120
    end
  end
end

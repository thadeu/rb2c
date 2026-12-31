# frozen_string_literal: true

require 'json'
require 'open3'
require 'rb2c/error'
require 'rb2c/tui/screen'

module RB2C
  module Machine
    # Runs the programs of the machine. When rb2c is itself a pack, its variables are only for its own Ruby.
    module Outside
      OLDEST = '4.0'

      # The files that run in the Ruby of the app
      INSIDE = File.expand_path('../inside', __dir__)

      Step = Data.define(:name, :time, :value)
      DOCKER = 'use `rb2c build --docker`, that makes a file for Linux'

      private

      # The file `env` of the pack has the variables that launcher.c changed. The others are of the person.
      def outside
        root = ENV.fetch('RB2C_ROOT', nil) or return {}

        File.readlines("#{root}/env", chomp: true).filter_map do |line|
          name, kind, value = line.match(/\A(\w+)([?+:!-]?)=(.*)/).captures
          next if name == 'LANG' || (kind == '?' && ENV.fetch(name, nil) != value.gsub('$ROOT', root))

          [name, ENV.fetch("RB2C_WAS_#{name}", nil)]
        end.to_h.merge('RB2C_ROOT' => nil)
      end

      # -x shows each command.
      def run(*command, **)
        warn command.join(' ') if ENV['RB2C_SHOW']
        output, errors, status = Open3.capture3(outside, *command, **)
        raise Error, "#{command.first(3).join(' ')} failed:\n#{errors}#{output}" unless status.success?

        output
      rescue Errno::ENOENT
        raise Error, "there is no Ruby here. Install Ruby #{OLDEST} or newer, or #{DOCKER}" if command.first == 'ruby'

        raise Error, "there is no `#{command.first}` here. Install it first"
      end

      def cc(*) = run(ENV.fetch('CC', 'cc'), *)

      # Of the Ruby in the PATH, which is the one that will load the extension.
      def headers
        script = 'puts RbConfig::CONFIG.values_at(%q(rubyhdrdir), %q(rubyarchhdrdir))'

        run('ruby', '-rrbconfig', '-e', script).lines(chomp: true).map { "-I#{it}" }
      end

      # A file that `require` loads. output: without the end of its name, which is not the same in each system.
      def shared(output, *)
        return cc(*Builder::FLAGS, '-bundle', '-undefined', 'dynamic_lookup', *, '-o', "#{output}.bundle") if mac?

        cc(*Builder::FLAGS, *Builder::GCC, '-fPIC', '-shared', *, '-o', "#{output}.so", '-s', '-lm')
      end

      def mac? = Target.here.os == 'darwin'

      # The Ruby of the app, and its gems. An old Ruby cannot read survey.rb, so its version comes first.
      def look_at(app, *names)
        version = run('ruby', '-e', 'puts RUBY_VERSION', chdir: app).lines(chomp: true).last
        old = (version.split('.').map(&:to_i) <=> OLDEST.split('.').map(&:to_i)).negative?
        wrong = "a pack needs Ruby #{OLDEST} or newer, and `ruby` here is #{version}"
        raise OldRuby, "#{wrong}. Install it, or #{DOCKER}" if old

        JSON.parse(run('ruby', "#{INSIDE}/survey.rb", app, *names, chdir: app).lines.last, symbolize_names: true)
      rescue OldRuby
        raise
      rescue Error => e
        raise Error, "the gems are not ready: #{short(e.message)}"
      end

      # The first line is the command, and the next one is what Ruby said. Before `bundle install`, it names every gem.
      def short(message)
        first, second = message.lines(chomp: true)
        text = (second || first).sub(/\A\S+:\d+:in .+?': /, '')
        names = text[/\ACould not find (.+) in locally installed gems/, 1]&.split(', ')
        return text unless names

        more = " and #{names.size - 2} more" if names.size > 2

        "#{names.first(2).join(', ')}#{more} not found. Run `bundle install`"
      end

      # What a part of the build made, and how long it took. It changes nothing, so it can run inside of a `go`.
      def step(name)
        TUI::Screen.text = name
        start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        value = yield

        Step.new(name, Process.clock_gettime(Process::CLOCK_MONOTONIC) - start, value)
      end

      # Keeps the time of a step, and gives what it made.
      def note(step)
        @times[step.name] = step.time

        step.value
      end
    end
  end
end

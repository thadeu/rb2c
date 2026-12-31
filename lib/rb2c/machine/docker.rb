# frozen_string_literal: true

require 'rb2c/machine/outside'
require 'rb2c/machine/target'
require 'rb2c/tasks'

module RB2C
  module Machine
    # Makes a file for a Linux that is not this machine: the same rb2c, with the Ruby of an image.
    class Docker
      include Outside

      HOME = File.expand_path('../../..', __dir__)

      # The gems of this machine are not for that one, so the ones of a Gemfile are installed once in a volume.
      INSIDE = <<~SH
        ruby -e 'exit RUBY_VERSION.to_f >= 4' || { echo "rb2c: it needs Ruby 4.0 or newer, and the image has $(ruby -v)" >&2; exit 1; }

        if [ -f "$RB2C_APP/Gemfile" ]; then
          (cd "$RB2C_APP" && { bundle check >/dev/null 2>&1 || bundle install >&2; }) || exit 1
        fi

        exec ruby -I /ract /rb2c/exe/rb2c build "$@"
      SH

      # app: the folder of the app. paths: what the person wrote.
      def initialize(target, app, paths)
        raise Error, "#{target} needs #{target.machine}: Docker only has Linux" unless target.os == 'linux'

        @target = target
        @app = File.expand_path(app)
        @here = Dir.pwd

        check(paths)
        raise Error, "#{target} needs Docker here, and it does not run" unless ready?
      end

      # What the build prints. The noise of Docker and Bundler is only for `loud`, and for when it fails.
      def build(args, loud: false)
        command = ['docker', 'run', '--rm', '--init', '--platform', @target.to_s, *volumes, *variables,
                   '--entrypoint', 'sh', image, '-c', INSIDE, 'rb2c', *args,]

        return system(outside, *command) ? nil : raise(Error, 'the build in Docker failed') if loud

        output, errors, status = Open3.capture3(outside, *command)
        raise Error, "the build in Docker failed:\n#{errors.delete_prefix('rb2c: ')}" unless status.success?

        output
      end

      private

      # Docker gets the current folder and nothing else. A file outside of it would be lost.
      def check(paths)
        everything = ['/', Dir.home].include?(@here)
        raise Error, "go to the folder of the app first. Docker would get all of #{@here}" if everything

        wrong = [*paths, @app].find { !"#{File.expand_path(it)}/".start_with?("#{@here}/") }
        raise Error, "#{wrong} is outside of this folder, and Docker only gets #{@here}" if wrong
      end

      def ready? = system(outside, 'docker', 'info', out: File::NULL, err: File::NULL)

      # An image of yours has its gems in its own place. A gem in C is only for one version of Ruby.
      def volumes
        list = ["rb2c-cache-#{@target.arch}:/root/.cache", "#{@here}:#{@here}", "#{HOME}:/rb2c:ro"]
        list << "#{Tasks::RACT}:/ract:ro" if Tasks::RACT
        list << "rb2c-gems-#{version}-#{@target.arch}:/usr/local/bundle" unless ENV['RB2C_IMAGE']

        ['-w', @here, *list.flat_map { ['-v', it] }]
      end

      def variables
        list = { 'RB2C_APP' => @app, 'RB2C_HOME' => Dir.home, 'BUNDLE_FROZEN' => 'true' }
        list['BUNDLE_WITHOUT'] = ENV['BUNDLE_WITHOUT'] if ENV['BUNDLE_WITHOUT']

        # On Linux, a file that Docker writes is of root
        list['RB2C_OWNER'] = "#{Process.uid}:#{Process.gid}" unless mac?

        list.flat_map { |name, value| ['-e', "#{name}=#{value}"] }
      end

      def image = ENV['RB2C_IMAGE'] || "ruby:#{version}"

      # RB2C_RUBY, or the one that the app asks for, or the one of this machine.
      def version
        file = "#{@app}/.ruby-version"
        asked = File.read(file)[/^(?:ruby-)?(\d[\d.]*)\s*$/, 1] if File.file?(file)

        @version ||= ENV['RB2C_RUBY'] || asked || [RUBY_VERSION[/\d+\.\d+/], OLDEST].max
      end
    end
  end
end

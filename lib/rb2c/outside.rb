# frozen_string_literal: true

require 'json'
require 'open3'

module RB2C
  # Runs the programs of the machine. When rb2c is itself a pack, its variables are only for its own Ruby.
  module Outside
    OWN = ['RUBYLIB', 'RUBYOPT', 'GEM_HOME', 'GEM_PATH', 'SSL_CERT_FILE', 'BUNDLE_GEMFILE', 'BUNDLE_APP_CONFIG',
           'BUNDLE_WITHOUT', 'BUNDLE_PATH', 'BUNDLE_DEPLOYMENT', 'BUNDLE_ONLY',].freeze

    OLDEST = '4.0'

    private

    def outside
      return {} unless ENV['RB2C_ROOT']

      OWN.to_h { [it, ENV.fetch("RB2C_WAS_#{it}", nil)] }.merge('RB2C_ROOT' => nil)
    end

    def run(*command, **)
      output, errors, status = Open3.capture3(outside, *command, **)
      raise Error, "#{command.first(3).join(' ')} failed:\n#{errors}#{output}" unless status.success?

      output
    rescue Errno::ENOENT
      raise Error, "there is no `#{command.first}` here. Install it first"
    end

    # The Ruby of the app, and its gems. An old Ruby cannot read survey.rb, so its version comes first.
    def look_at(app, *names)
      version = run('ruby', '-e', 'puts RUBY_VERSION', chdir: app).lines(chomp: true).last
      old = (version.split('.').map(&:to_i) <=> OLDEST.split('.').map(&:to_i)).negative?
      raise OldRuby, "a pack needs Ruby #{OLDEST} or newer, and `ruby` here is #{version}" if old

      JSON.parse(run('ruby', "#{__dir__}/survey.rb", app, *names, chdir: app).lines.last, symbolize_names: true)
    end

    def step(name)
      start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      yield

      @times[name] = Process.clock_gettime(Process::CLOCK_MONOTONIC) - start
    end
  end
end

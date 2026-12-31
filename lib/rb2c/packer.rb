# frozen_string_literal: true

require 'fileutils'
require 'json'
require 'open3'
require 'rb2c/audit'
require 'rb2c/audit/secrets'
require 'rb2c/builder'
require 'rb2c/compiler/unit'
require 'rb2c/machine/outside'
require 'rb2c/machine/target'
require 'rb2c/packer/archive'
require 'rb2c/packer/commands'
require 'rb2c/packer/contents'
require 'rb2c/packer/gem_files'
require 'rb2c/packer/linux'
require 'rb2c/packer/mac'
require 'rb2c/packer/requires'
require 'rb2c/packer/ruby_files'
require 'rb2c/packer/script'
require 'rb2c/tasks'

module RB2C
  # Makes one file from an app with a Gemfile, such as a Rails app: Ruby, the gems, the libraries and the app.
  # It uses the Ruby and the gems that are installed, so it runs where the app already runs.
  class Packer
    include Commands
    include GemFiles
    include Machine::Outside
    include RubyFiles
    include Tasks
    include(Machine::Target.here.os == 'darwin' ? Mac : Linux)

    # secrets: paths that went in, and can be there by mistake. oldest: the macOS that the file is for.
    attr_reader :times, :unit, :secrets, :oldest

    # libraries: names of libraries that a gem opens by itself, such as libvips.so.42. No file says that it needs them.
    # gems: names of gems that also go to C. The others stay as they are.
    # env: variables for when the machine has none. trim: a smaller file, in more time.
    def initialize(script, folder, libraries: [], gems: [], **more)
      @script = script
      @app = script.root
      @work = folder
      @root = "#{folder}/root"

      @libraries = libraries
      @gems = gems
      @trim = more[:trim]

      # A pack never says if it runs in production or in development. The machine does, or its own --env
      @env = more[:env] || {}

      @times = {}
    end

    def pack(output)
      FileUtils.mkdir_p(@root)

      @ruby = note step('survey') { survey }

      copy_all(output)

      note step('ruby to C') { compile }
      note step('libraries') { copy_libraries }
      note step('settings') { write_settings }

      note step(@trim ? 'xz' : 'gzip') { join(output) }
    end

    # The folders that went in, and that only a developer needs.
    def extra = Audit::WEIGHT.select { File.directory?("#{@root}/app/#{it}") }

    private

    # None of them needs what another one makes.
    def copy_all(output)
      TUI::Screen.text = 'ruby, gems and app'

      tasks = [
        go { step('ruby') { copy_ruby } },
        go { step('gems') { copy_gems } },
        go { step('app') { copy_app(output) } },
        go { step('launcher') { make_launcher } },
      ]

      ruby, gems, @secrets, @launcher = wait(tasks).map { note(it) }
      @in_place = ruby.merge(gems)
    end

    def survey
      look_at(@app, *(File.file?("#{@app}/Gemfile") ? [] : required))
    end

    # What the code requires, when there is no Gemfile to say it.
    def required
      contents = Contents.new(@app, only: @script.files)
      files = contents.each.filter_map { |path, stat| path if stat.file? }

      files.select { it.end_with?('.rb') || it == @script.name }
           .flat_map { Requires.new("#{@app}/#{it}").names }.uniq
    end

    def copy(from, to)
      FileUtils.mkdir_p(File.dirname(to))
      FileUtils.cp_r(from, to, preserve: true)
    end

    # Gives the secrets that went in.
    def copy_app(output)
      FileUtils.mkdir_p("#{@root}/app")

      made = [output, @work]

      # The gems have their own place in the pack, also when they are installed inside the app
      gems = @ruby[:gems].reject { it[:path] }.map { it[:base] }.uniq
      secrets = []

      Contents.new(@app, made: made + gems, only: @script.files).each do |path, stat|
        target = "#{@root}/app/#{path}"
        next FileUtils.mkdir_p(target) if stat.directory?

        secrets << path if stat.file? && Audit::Secrets.secret?(@app, path)
        FileUtils.copy_entry("#{@app}/#{path}", target, true)
      end

      secrets
    end

    # The methods of the app, and of the gems of `--gem`, that calculate. An app without them does not need gcc.
    def compile
      @unit = Compiler::Unit.new(code)
      return if @unit.entries.empty?

      native("#{File.dirname(@root)}/app.c")
      @unit.entries.keys.map(&:file).uniq.each { File.binwrite(it, @unit.ruby_code(it)) }
    end

    # A template of a generator ends in .rb too, and is not Ruby.
    def code
      gems = @ruby[:gems].select { it[:path] && it[:dir] != @app }.map { "#{gem_folder(it)}/" }
      own = Dir["#{@root}/app/**/*.rb"].reject { |path| gems.any? { path.start_with?(it) } }

      (own | @gems.flat_map { gem_code(it) }).select { File.file?(it) && Prism.parse_file_success?(it) }
    end

    def native(code)
      headers = @ruby[:headers].map { "-I#{it}" }

      FileUtils.mkdir_p("#{@root}/native")
      File.write(code, @unit.c_code)
      shared("#{@root}/native/rb2c_app", *headers, code)
    end

    def write_settings
      ['start', 'preload', 'env_file'].each { FileUtils.cp("#{INSIDE}/#{it}.rb", "#{@root}/#{it}.rb") }
      copy(@launcher, "#{@root}/bin/ruby")
      write_commands
      copy_system

      File.write("#{@root}/main", @script.name.to_s)
      File.write("#{@root}/prefix", @ruby[:prefix])
      File.write("#{@root}/env", env.map { |key, value| "#{key}=#{value}\n" }.join)
    end

    def env
      library = "$ROOT/ruby/lib/ruby/#{@ruby[:api]}"
      list = { 'PATH+' => '$ROOT/bin', 'RUBYLIB:' => "#{library}:#{library}/#{@ruby[:arch]}",
               'RUBYOPT-' => '-r$ROOT/preload.rb',
               'BUNDLER_SETUP!' => '', 'GEM_HOME' => '$ROOT/gems', 'GEM_PATH' => '$ROOT/gems', }.merge(system_env)
      list.merge!(bundle) if File.file?("#{@root}/app/Gemfile")

      list.merge(@env.transform_keys { "#{it}?" })
    end

    # With the BUNDLE_PATH of the machine, the app would load the gems of the machine and not its own.
    def bundle
      { 'BUNDLE_GEMFILE' => '$ROOT/app/Gemfile', 'BUNDLE_APP_CONFIG' => '$ROOT/bundle',
        'BUNDLE_WITHOUT' => @ruby[:without],
        'BUNDLE_PATH!' => '', 'BUNDLE_DEPLOYMENT!' => '', 'BUNDLE_ONLY!' => '', }
    end
  end
end

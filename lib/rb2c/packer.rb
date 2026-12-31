# frozen_string_literal: true

require 'fileutils'
require 'json'
require 'open3'
require 'rb2c/archive'
require 'rb2c/builder'
require 'rb2c/contents'
require 'rb2c/gem_files'
require 'rb2c/keep'
require 'rb2c/libraries'
require 'rb2c/outside'
require 'rb2c/requires'
require 'rb2c/ruby_files'
require 'rb2c/script'
require 'rb2c/secrets'
require 'rb2c/unit'

module RB2C
  # Makes one file from an app with a Gemfile, such as a Rails app: Ruby, the gems, the libraries and the app.
  # It uses the Ruby and the gems that are installed, so it runs where the app already runs.
  class Packer
    include GemFiles
    include Libraries
    include Outside
    include RubyFiles

    # An app with a `config.ru`, when nobody says something else: what it writes, and its variables.
    WEB = { keep: ['storage', 'log', 'tmp', 'tmp/pids', 'tmp/cache'].freeze,
            env: { 'RAILS_ENV' => 'production', 'RACK_ENV' => 'production' }.freeze, }.freeze
    RAILS = ['bin/rails', 'server'].freeze
    HINT = 'as in --command exe/tool'

    ZONES = '/usr/share/zoneinfo'
    CERTIFICATES = '/etc/ssl/certs/ca-certificates.crt'

    # secrets, packs: paths that went in, and can be there by mistake.
    attr_reader :times, :unit, :secrets, :packs

    # libraries: names of libraries that a gem opens by itself, such as libvips.so.42. ldd does not see those.
    # gems: names of gems that also go to C. The others stay as they are.
    # keep: folders that the app writes, such as public/uploads. env: variables for when the machine has none.
    # script: a Script, which is a tool, also in the folder of a web app.
    def initialize(app, folder, command: nil, script: nil, **more)
      @app = File.expand_path(app)
      @work = folder
      @root = "#{folder}/root"
      @only = script&.files
      script ? @command = [script.name] : find_kind(command)
      settle(@web ? WEB : { keep: [], env: {} }, more)
      @times = {}
      @secrets = []
      @packs = []

      raise Error, "#{app == '.' ? 'this folder' : app} has no bin/rails: say what to run, #{HINT}" unless @command
      raise Error, 'build needs Linux. On a Mac, use the rb2c of brew or curl' unless RUBY_PLATFORM.include?('linux')
    end

    def pack(output)
      FileUtils.mkdir_p(@root)

      step('survey') { @ruby = survey }
      step('ruby') { copy_ruby }
      step('gems') { copy_gems }
      step('app') { copy_app(output) }
      step('ruby to C') { compile }
      step('libraries') { copy_libraries }
      step('settings') { write_settings }

      name = File.basename(output)
      step('gzip') { Archive.new(@root).write(output, launcher:, name:, web: @web) }
    end

    private

    def find_kind(command)
      @web = File.file?("#{@app}/config.ru")
      @command = command || (RAILS if @web && File.file?("#{@app}/#{RAILS.first}"))
    end

    def settle(usual, more)
      @libraries, @gems = more.values_at(:libraries, :gems).map { it || [] }
      @keep = Keep.new(@app, [*usual[:keep], *more[:keep]])
      @env = usual[:env].merge(more[:env] || {})
    end

    def survey
      look_at(@app, *(File.file?("#{@app}/Gemfile") ? [] : required))
    end

    # What the code requires, when there is no Gemfile to say it.
    def required
      files = Contents.new(@app, keep: @keep.paths, only: @only).each.filter_map { |path, stat| path if stat.file? }

      files.select { it.end_with?('.rb') || it == @command.first }
           .flat_map { Requires.new("#{@app}/#{it}").names }.uniq
    end

    def copy(from, to)
      FileUtils.mkdir_p(File.dirname(to))
      FileUtils.cp_r(from, to, preserve: true)
    end

    def copy_app(output)
      FileUtils.mkdir_p("#{@root}/app")

      made = [output, "#{output}.part", "#{output}.data", @work]

      # The gems have their own place in the pack, also when they are installed inside the app
      gems = @ruby[:gems].reject { it[:path] }.map { it[:base] }.uniq

      Contents.new(@app, keep: @keep.paths, made: made + gems, only: @only).each do |path, stat|
        target = "#{@root}/app/#{path}"
        next FileUtils.mkdir_p(target) if stat.directory?

        notice(path) if stat.file?
        FileUtils.copy_entry("#{@app}/#{path}", target, true)
      end

      @keep.link("#{@root}/app")
      find_command
    end

    def notice(path)
      @secrets << path if Secrets.secret?(@app, path)
      @packs << path if Archive.pack?("#{@app}/#{path}")
    end

    # A pack that cannot start is not worth its time.
    def find_command
      name = @command.first
      return if ["#{@root}/app/#{name}", "#{@root}/app/bin/#{name}"].any? { File.file?(it) }
      return if @web && @ruby[:gems].any? { it[:commands].include?(name) }

      raise Error, "there is no command `#{name}` in this app"
    end

    # The methods of the app, and of the gems of `--gem`, that calculate. An app without them does not need gcc.
    def compile
      @unit = Unit.new(code)
      return if @unit.entries.empty?

      native("#{File.dirname(@root)}/app.c")
      @unit.entries.keys.map(&:file).uniq.each { File.binwrite(it, @unit.ruby_code(it)) }
    end

    # A template of a generator ends in .rb too, and is not Ruby.
    def code
      gems = @ruby[:gems].select { it[:path] }.map { "#{gem_folder(it)}/" }
      own = Dir["#{@root}/app/**/*.rb"].reject { |path| gems.any? { path.start_with?(it) } }

      (own | @gems.flat_map { gem_code(it) }).select { File.file?(it) && Prism.parse_file_success?(it) }
    end

    def native(code)
      headers = @ruby[:headers].map { "-I#{it}" }

      FileUtils.mkdir_p("#{@root}/native")
      File.write(code, @unit.c_code)
      run(ENV.fetch('CC', 'gcc'), *Builder::FLAGS, '-fPIC', '-shared', *headers, code,
          '-o', "#{@root}/native/rb2c_app.so", '-s', '-lm')
    end

    def write_settings
      ['start', 'preload'].each { FileUtils.cp("#{__dir__}/#{it}.rb", "#{@root}/#{it}.rb") }
      copy(launcher, "#{@root}/bin/ruby")
      copy_zones
      copy(CERTIFICATES, "#{@root}/share/certificates.crt") if File.file?(CERTIFICATES)

      File.write("#{@root}/command", [@web ? 'web' : 'tool', *@command].join("\n"))
      File.write("#{@root}/keep", @keep.folders.join("\n"))
      File.write("#{@root}/prefix", @ruby[:prefix])
      File.write("#{@root}/env", env.map { |key, value| "#{key}=#{value}\n" }.join)
    end

    # Only TZInfo reads them.
    def copy_zones
      return unless @ruby[:gems].any? { it[:gem] == 'tzinfo' } && File.directory?(ZONES)

      copy(ZONES, "#{@root}/share/zoneinfo")
      FileUtils.rm_rf(["#{@root}/share/zoneinfo/right", "#{@root}/share/zoneinfo/posix"])
    end

    def env
      library = "$ROOT/ruby/lib/ruby/#{@ruby[:api]}"
      list = { 'RUBYLIB:' => "#{library}:#{library}/#{@ruby[:arch]}", 'RUBYOPT-' => '-r$ROOT/preload.rb',
               'GEM_HOME' => '$ROOT/gems', 'GEM_PATH' => '$ROOT/gems', 'LANG?' => 'C.UTF-8', }
      list['SSL_CERT_FILE?'] = '$ROOT/share/certificates.crt' if File.file?("#{@root}/share/certificates.crt")
      list.merge!(bundle) if File.file?("#{@root}/app/Gemfile")
      list['PATH+'] = '$ROOT/bin' if @web

      list.merge(@env.transform_keys { "#{it}?" })
    end

    # With the BUNDLE_PATH of the machine, the app would load the gems of the machine and not its own.
    def bundle
      { 'BUNDLE_GEMFILE' => '$ROOT/app/Gemfile', 'BUNDLE_APP_CONFIG' => '$ROOT/bundle',
        'BUNDLE_WITHOUT' => @ruby[:without],
        'BUNDLE_PATH!' => '', 'BUNDLE_DEPLOYMENT!' => '', 'BUNDLE_ONLY!' => '', }
    end

    # Made once by `make runtime`, or now.
    def launcher
      ready = ENV['RB2C_LAUNCHER'] || "#{__dir__}/launcher"
      return ready if File.file?(ready)

      @launcher ||= "#{File.dirname(@root)}/launcher".tap do |path|
        run(ENV.fetch('CC', 'gcc'), '-O2', '-static', '-s', "#{__dir__}/c/launcher.c", '-o', path, '-lz')
      end
    end
  end
end

# frozen_string_literal: true

require 'fileutils'
require 'json'
require 'pty'

# The secrets are made here, so that no key is in the repository.
RSpec.describe RB2C::Packer do
  around do |example|
    Dir.mktmpdir do |folder|
      @folder = folder
      example.run
    end
  end

  def app
    @app ||= "#{@folder}/web".tap do |path|
      FileUtils.cp_r("#{Helpers::FIXTURES}/web", path)

      File.write("#{path}/.rb2cignore", "# secrets\n*.key\nprivate.pem\n")
      File.write("#{path}/.env", 'SECRET=1')
      FileUtils.mkdir_p("#{path}/storage")
      File.write("#{path}/config/master.key", 'secret')
      File.write("#{path}/config/private.pem", '-----BEGIN PRIVATE KEY-----')
      File.write("#{path}/config/public.pem", '-----BEGIN PUBLIC KEY-----')
    end
  end

  # The fixture has only gems that the image has, so its lock is made without the network.
  def pack(home: nil, without: nil, **)
    env = { 'BUNDLE_GEMFILE' => "#{app}/Gemfile", 'BUNDLE_WITHOUT' => without }
    env.merge!('GEM_HOME' => home, 'GEM_PATH' => home) if home
    output, status = Bundler.with_unbundled_env { Open3.capture2e(env, 'bundle', 'lock', '--local', chdir: app) }
    raise output unless status.success?

    packer = described_class.new(RB2C::Packer::Script.of(app), "#{@folder}/work", **)
    Bundler.with_unbundled_env { with_gemfile(env) { packer.pack("#{@folder}/packed") } }

    packer
  end

  def with_gemfile(env)
    before = ENV.to_h
    ENV.update(env)

    yield
  ensure
    ENV.replace(before)
  end

  # The app has no main.rb, so its command comes first.
  def packed(*args, env: {})
    args = ['bin/server'] if args.empty?
    clean = { 'PATH' => '/usr/bin:/bin', 'HOME' => @folder, **env }
    output, status = Open3.capture2e(clean, "#{@folder}/packed", *args, chdir: @folder, unsetenv_others: true)

    [output, status]
  end

  it 'runs an app without the Ruby of the machine' do
    packer = pack
    packed('server', 'one')
    output, status = packed('server', 'one', 'two')

    expect(status).to be_success, output
    expect(JSON.parse(output)).to eq(
      'args' => ['one', 'two'], 'child' => "#{RUBY_VERSION} 99.0.0", 'find' => '99.0.0',
      'runs' => 2, 'loud' => 0.705639, 'c' => true,
      'yaml' => { 'name' => 'web' }, 'digest' => 'ca978112', 'data' => 'the data of the file',
      'env' => [nil, nil], 'secrets' => ['.env', 'config/public.pem']
    )
    expect(packer.secrets).to eq(['.env'])
    expect(Dir.children("#{@folder}/.cache/rb2c/packed")).to contain_exactly('lock', 'versions')
  end

  it 'makes a smaller file with trim, that says the same' do
    pack
    usual = [File.size("#{@folder}/packed"), packed.first]
    FileUtils.rm_rf(["#{@folder}/work", "#{@folder}/.cache/rb2c/packed"])
    pack(trim: true)

    expect(File.size("#{@folder}/packed")).to be < usual.first * 0.8
    expect(packed.first).to eq(usual.last)

    File.open("#{@folder}/packed", 'r+b') { |file| file.seek(3_000_000) && file.write("\0" * 4096) }
    FileUtils.rm_rf("#{@folder}/.cache/rb2c/packed")
    expect(packed.first).to include('damaged')
  end

  it 'opens its files once, also when many start together' do
    pack
    results = Array.new(4) { Thread.new { packed } }.map(&:value)

    expect(results.map { |_, status| status.success? }).to all(be(true))
    expect(Dir.children("#{@folder}/.cache/rb2c/packed/versions").size).to eq(1)
  end

  it 'starts again when the first run did not end' do
    pack
    packed
    versions = "#{@folder}/.cache/rb2c/packed/versions"
    id = Dir.children(versions).first
    File.rename("#{versions}/#{id}", "#{versions}/.#{id}")
    File.delete("#{versions}/.#{id}/start.rb")

    expect(packed.last).to be_success
    expect(Dir.children(versions)).to eq([id])
  end

  # Another process has the lock, so the first start has to wait, and the ball has the time to turn.
  it 'shows a ball in a terminal while it opens' do
    pack
    FileUtils.mkdir_p("#{@folder}/.cache/rb2c/packed")
    text = +''

    File.open("#{@folder}/.cache/rb2c/packed/lock", 'w') do |lock|
      lock.flock(File::LOCK_EX)
      env = { 'TERM' => 'xterm', 'NO_COLOR' => nil, 'RB2C_DATA' => "#{@folder}/.cache/rb2c/packed" }

      PTY.spawn(env, "#{@folder}/packed", 'bin/server') do |output, _, _|
        text << output.readpartial(4096) until text.include?('0.5s')
        lock.flock(File::LOCK_UN)
        loop { text << output.readpartial(4096) }
      rescue EOFError, Errno::EIO
        break
      end
    end

    expect(text.force_encoding('UTF-8')).to match(/\e\[33m[◐◓◑◒]\e\[0m opening packed \e\[90m0\.3s/)
    expect(text.split("\r\e[K").last).not_to include('opening')
  end

  it 'compiles the gems of --gem, and never loads the ones of the machine' do
    File.write("#{app}/bin/server", <<~RUBY)
      require 'bundler/setup'
      require 'find'
      p Find.total('abc'), Find.method(:total).source_location, ENV.fetch('BUNDLE_PATH', nil)
    RUBY
    packer = pack(gems: ['find'])
    machine = { 'BUNDLE_PATH' => '/nowhere', 'BUNDLE_GEMFILE' => '/other/Gemfile', 'BUNDLE_DEPLOYMENT' => '1' }
    output, = packed(env: machine)

    expect(output).to eq("294\nnil\nnil\n")
    expect(packer.unit.entries.keys.map(&:title)).to include('Find.total')
  end

  it 'takes --env, and the machine comes first' do
    File.write("#{app}/bin/server", "puts ENV.fetch('COLOR')")
    pack(env: { 'COLOR' => 'red' })

    expect([packed.first, packed(env: { 'COLOR' => 'blue' }).first]).to eq(["red\n", "blue\n"])
  end

  it 'does not put the last pack, the files that it opened and its own work into the new one' do
    File.write("#{app}/bin/server", "puts Dir['**/*'].grep_v(/vendor|bin|lib|config|Gemfile/)")
    @folder = app
    sizes = Array.new(2) do
      FileUtils.rm_rf("#{app}/work")
      pack
      expect(packed(env: { 'RB2C_DATA' => "#{app}/opened" }).first.split).to eq(['storage'])

      File.size("#{app}/packed")
    end

    expect(sizes.max - sizes.min).to be < 1_000

    # The same for one with another name
    File.rename("#{app}/packed", "#{app}/other")
    FileUtils.rm_rf("#{app}/work")
    pack
    expect(File.size("#{app}/packed") - sizes.min).to be < 1_000
  end

  it 'takes the variables of a file, and the machine comes first' do
    File.write("#{app}/bin/server", "p ENV.values_at('ONE', 'TWO', 'THREE'), ARGV")
    pack(env: { 'TWO' => 'of the build' })
    File.write("#{@folder}/.env", "ONE=1\nTWO=2\nTHREE=3\n")
    all = %(["1", "2", "mine"]\n)

    expect(packed('--env', '.env', 'server', env: { 'THREE' => 'mine' }).first).to eq("#{all}[]\n")
    expect(packed('--env=.env', 'server', 'x', env: { 'THREE' => 'mine' }).first).to eq("#{all}[\"x\"]\n")
    expect(packed(env: { 'THREE' => 'mine', 'RB2C_ENV' => '.env' }).first).to eq("#{all}[]\n")
    expect(packed('--env', 'nothing', 'server').first).to match(/\Arb2c: --env: No such file or directory.*nothing\n\z/)
  end

  it 'compiles all the Ruby of the app, and leaves what is not Ruby' do
    File.write("#{app}/root.rb", 'def total(n) = n.times.sum { |i| i }')
    File.write("#{app}/lib/template.rb", 'class <%= name %>')

    titles = pack.unit.entries.keys.map(&:title)

    expect(titles).to contain_exactly('Object#total', 'Peaks.loud')
  end

  # With two copies, each constant has two values, and its methods stay in Ruby.
  it 'takes the gems once, also when they are installed inside the app' do
    rake = Gem.loaded_specs.fetch('rake')
    { rake.full_gem_path => 'gems', rake.loaded_from => 'specifications' }.each do |from, to|
      FileUtils.mkdir_p("#{app}/vendor/mine/#{to}")
      FileUtils.cp_r(from, "#{app}/vendor/mine/#{to}")
    end
    File.write("#{app}/bin/server", "require 'bundler/setup'\nrequire 'rake'\nputs Rake::VERSION, Dir['vendor/*']\n")
    pack(home: "#{app}/vendor/mine")

    expect(packed.first).to eq("#{rake.version}\nvendor/find\n")
  end

  it 'has the gems of all the groups, and says it when BUNDLE_WITHOUT left out one that the app needs' do
    File.write("#{app}/Gemfile", "\ngroup(:development) { gem 'json', require: 'json/nothing' }\n", mode: 'a')
    File.write("#{app}/bin/server", "require 'bundler/setup'\nBundler.require(ENV['GROUP'])\nputs JSON::VERSION")
    pack
    expect(packed(env: { 'GROUP' => 'development' }).first).to include('GemRequireError', 'json/nothing')

    FileUtils.rm_rf("#{@folder}/work")
    pack(without: 'development:test')
    expect(packed(env: { 'GROUP' => 'development' }).first).to match(/\Arb2c: the app asks for its gems of dev.*\n\z/)
  end

  it 'says that a gem of --gem is not there' do
    expect { pack(gems: ['nothing']) }.to raise_error(RB2C::Error, /--gem nothing: it is not/)
  end

  it 'gives the error of a step that runs in a go, and only once' do
    FileUtils.mv("#{app}/vendor/find", "#{@folder}/find")
    File.write("#{app}/Gemfile", File.read("#{app}/Gemfile").sub('vendor/find', '../find'))

    expect { expect { pack }.to raise_error(RB2C::Error, /find-99.0.0 is in .*outside the app/) }
      .not_to output.to_stderr_from_any_process
  end

  # Its Gemfile has no Ract, and the machine of the spec can have it.
  it 'has Ract in every file, for Ruby 4.1' do
    skip 'Ract needs Ruby 4.1' unless RB2C::Tasks::NEW
    File.write("#{app}/bin/server", <<~RUBY)
      require 'bundler/setup'
      require 'ract'
      p Ract.all((1..3).map { |n| Ract.go { n * 2 } }), Gem.loaded_specs.key?('ract'), $LOADED_FEATURES.grep(/ract.rb/)
    RUBY
    pack

    expect(packed.first).to match(%r{\A\[2, 4, 6\]\nfalse\n\[".*/versions/\h+/ract/ract\.rb"\]\n\z})
  end

  it 'runs a command of a gem, and says when there is none' do
    pack

    expect(packed('rake', '--version').first).to start_with('rake, version')
    expect(packed('bundle', 'exec', 'rake', '--version').first).to start_with('rake, version')
    expect(packed('nothing')).to match([a_string_including('no command `nothing`'), have_attributes(success?: false)])
  end

  it 'says that a file is damaged' do
    pack
    path = "#{@folder}/packed"
    File.open(path, 'r+b') { |file| file.seek(File.size(path) / 2) && file.write("\0" * 4096) }

    expect(packed).to match([a_string_including('damaged'), have_attributes(success?: false)])
  end

  it 'gives RB2CMAXPROCS to Ruby, as the number of Ractors that run at the same time' do
    File.write("#{app}/bin/server", "p ENV.fetch('RUBY_MAX_CPU', nil)\n")
    pack

    expect([packed.first, packed(env: { 'RB2CMAXPROCS' => '2' }).first]).to eq(["nil\n", "\"2\"\n"])
  end

  it 'does not load the Bundler of the machine, when a `bundle exec` starts it' do
    pack
    env = { 'BUNDLER_SETUP' => '/nowhere/bundler/setup', 'RUBYOPT' => '-r/nowhere/setup' }

    expect(packed('rake', '--version', env:).first).to start_with('rake, version')
  end

  it 'has YJIT on, and RUBY_YJIT_ENABLE=0 turns it off' do
    File.write("#{app}/bin/server", 'p RubyVM::YJIT.enabled?')
    pack

    expect([{}, { 'RUBY_YJIT_ENABLE' => '0' }].map { packed(env: it).first }).to eq(["true\n", "false\n"])
  end

  it 'says that Ruby cannot start in a folder with a space' do
    pack

    expect(packed(env: { 'RB2C_DATA' => "#{@folder}/a b" }).first).to match(/a b.* has a space.*Set RB2C_DATA/)
  end

  # Only the system may be there: nothing of Homebrew, and nothing of the Ruby that made it.
  it 'needs no library of the machine', :mac do
    pack
    packed
    files = Dir["#{@folder}/.cache/rb2c/packed/versions/*/**/*"].select { RB2C::Packer::MachO.file?(it) }
    needs = files.flat_map { RB2C::Packer::MachO.new(it).needs.map(&:text) }.uniq

    expect(needs).to include('@executable_path/../lib/libruby.4.1.dylib').or include(start_with('/usr/lib/'))
    expect(needs.grep_v(%r{\A(/usr/lib/|/System/|@)})).to eq([])
    expect(system('codesign', '-v', '--strict', "#{@folder}/packed")).to be(true)
  end

  it 'loads the gems of the app first, also when the folder of the files is a link' do
    Dir.mkdir("#{@folder}/there")
    File.symlink("#{@folder}/there", "#{@folder}/link")
    File.write("#{app}/bin/server", "require 'bundler/setup'\nrequire 'find'\nputs Find::VERSION")
    pack

    expect(packed(env: { 'RB2C_DATA' => "#{@folder}/link" }).first).to eq("99.0.0\n")
  end

  it 'gives examples, and not the files of the app, when the person says nothing' do
    pack
    output, status = Open3.capture2e({ 'HOME' => @folder }, "#{@folder}/packed")

    expect(output).to start_with("rb2c: there is no main.rb available\n")
    expect(output).to include("  #{@folder}/packed bin/rails server ").and not_include('bin/server')
    expect(status).not_to be_success
  end

  it 'gives a main.rb all the arguments, in the folder of the person' do
    File.write("#{app}/main.rb", "p ARGV, Dir.pwd == '#{File.realpath(@folder)}'\n")
    pack

    expect(packed('rake', '-x').first).to eq(%(["rake", "-x"]\ntrue\n))
  end

  # The PATH of the machine has no Ruby here, and an old bin/bundle asks for a Bundler that is not in the pack.
  it 'has its own ruby, bundle and gems for what a main.rb starts' do
    File.write("#{app}/bin/bundle", 'abort "the one of the app"')
    File.write("#{app}/main.rb", "Dir.chdir(__dir__)\nexec(*ARGV)")
    File.chmod(0o755, "#{app}/bin/server")
    pack
    runs = [['rake', '--version'], ['bundle exec rake --version'], ['bundle', 'exec', 'ruby', '-e', 'print 1'],
            ['ruby', '-e', 'exec(RbConfig.ruby, "-e", "print Gem.ruby == RbConfig.ruby")'],
            ['bin/server', 'x'],].map { packed(*it).first }

    expect(runs).to match([/\Arake, version/, /\Arake, version/, '1', 'true', /\A{"args":\["x"\]/])
  end
end

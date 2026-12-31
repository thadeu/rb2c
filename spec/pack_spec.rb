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
      File.write("#{path}/config/master.key", 'secret')
      File.write("#{path}/config/private.pem", '-----BEGIN PRIVATE KEY-----')
      File.write("#{path}/config/public.pem", '-----BEGIN PUBLIC KEY-----')
    end
  end

  # The fixture has only gems that the image has, so its lock is made without the network.
  def pack(home: nil, without: nil, volumes: ['storage'], **)
    env = { 'BUNDLE_GEMFILE' => "#{app}/Gemfile", 'BUNDLE_WITHOUT' => without }
    env.merge!('GEM_HOME' => home, 'GEM_PATH' => home) if home
    output, status = Bundler.with_unbundled_env { Open3.capture2e(env, 'bundle', 'lock', '--local', chdir: app) }
    raise output unless status.success?

    packer = described_class.new(app, "#{@folder}/work", volumes:, **)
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

  def packed(*, env: {})
    clean = { 'PATH' => '/usr/bin:/bin', 'HOME' => @folder }
    output, status = Open3.capture2e(clean.merge(env), "#{@folder}/packed", *, chdir: @folder, unsetenv_others: true)

    [output, status]
  end

  it 'runs an app without the Ruby of the machine, and keeps what it writes' do
    packer = pack(command: ['bin/server'])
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
    expect(Dir.children("#{@folder}/packed.data")).to include('storage', 'versions')
  end

  it 'makes a smaller file with trim, that says the same' do
    pack(command: ['bin/server'])
    usual = [File.size("#{@folder}/packed"), packed.first]
    FileUtils.rm_rf(["#{@folder}/work", "#{@folder}/packed.data"])
    pack(command: ['bin/server'], trim: true)

    expect(File.size("#{@folder}/packed")).to be < usual.first * 0.8
    expect(packed.first).to eq(usual.last)

    File.open("#{@folder}/packed", 'r+b') { |file| file.seek(3_000_000) && file.write("\0" * 4096) }
    FileUtils.rm_rf("#{@folder}/packed.data")
    expect(packed.first).to include('damaged')
  end

  it 'opens its files once, also when many start together' do
    pack(command: ['bin/server'])
    results = Array.new(4) { Thread.new { packed } }.map(&:value)

    expect(results.map { |_, status| status.success? }).to all(be(true))
    expect(Dir.children("#{@folder}/packed.data/versions").size).to eq(1)
  end

  it 'starts again when the first run did not end' do
    pack(command: ['bin/server'])
    packed
    versions = "#{@folder}/packed.data/versions"
    id = Dir.children(versions).first
    File.rename("#{versions}/#{id}", "#{versions}/.#{id}")
    File.delete("#{versions}/.#{id}/start.rb")

    expect(packed.last).to be_success
    expect(Dir.children(versions)).to eq([id])
  end

  # Another process has the lock, so the first start has to wait, and the ball has the time to turn.
  it 'shows a ball in a terminal while it opens' do
    pack(command: ['bin/server'])
    Dir.mkdir("#{@folder}/packed.data")
    text = +''

    File.open("#{@folder}/packed.data/lock", 'w') do |lock|
      lock.flock(File::LOCK_EX)
      env = { 'TERM' => 'xterm', 'NO_COLOR' => nil, 'RB2C_DATA' => "#{@folder}/packed.data" }

      PTY.spawn(env, "#{@folder}/packed") do |output, _, _|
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
    packer = pack(command: ['bin/server'], gems: ['find'])
    machine = { 'BUNDLE_PATH' => '/nowhere', 'BUNDLE_GEMFILE' => '/other/Gemfile', 'BUNDLE_DEPLOYMENT' => '1' }
    output, = packed(env: machine)

    expect(output).to eq("294\nnil\nnil\n")
    expect(packer.unit.entries.keys.map(&:title)).to include('Find.total')
  end

  it 'keeps the volumes between two versions, and takes --env' do
    FileUtils.mkdir_p("#{app}/public/uploads")
    File.write("#{app}/public/uploads/old", 'of the developer')
    File.write("#{app}/bin/server", <<~RUBY)
      File.write('public/uploads/file', ENV.fetch('COLOR'), mode: 'a')
      puts Dir.children('public/uploads'), File.read('public/uploads/file')
    RUBY
    pack(command: ['bin/server'], volumes: ['public/uploads/'], env: { 'COLOR' => 'red' })
    first = packed.first
    File.write("#{app}/new", 'another version')
    FileUtils.rm_rf("#{@folder}/work")
    pack(command: ['bin/server'], volumes: ['public/uploads'], env: { 'COLOR' => 'red' })

    expect([first, packed(env: { 'COLOR' => 'blue' }).first]).to eq(["file\nred\n", "file\nredblue\n"])
    expect(Dir.children("#{@folder}/packed.data/versions").size).to eq(2)
  end

  it 'does not put the last pack, its data and its own work into the new one' do
    File.write("#{app}/bin/server", "puts Dir['**/*'].grep_v(/vendor|bin|lib|config|Gemfile/)")
    @folder = app
    sizes = Array.new(2) do
      FileUtils.rm_rf("#{app}/work")
      pack(command: ['bin/server'])
      expect(packed.first.split).to eq(['storage'])

      File.size("#{app}/packed")
    end

    expect(sizes.max - sizes.min).to be < 1_000

    # The same for one with another name
    File.rename("#{app}/packed", "#{app}/other")
    FileUtils.rm_rf("#{app}/work")
    pack(command: ['bin/server'])
    expect(File.size("#{app}/packed") - sizes.min).to be < 1_000
  end

  it 'takes the variables of a file, and the machine comes first' do
    File.write("#{app}/bin/server", "p ENV.values_at('ONE', 'TWO', 'THREE'), ARGV")
    pack(command: ['bin/server'], env: { 'TWO' => 'of the build' })
    File.write("#{@folder}/.env", "ONE=1\nTWO=2\nTHREE=3\n")
    all = %(["1", "2", "mine"]\n)

    expect(packed('--env', '.env', env: { 'THREE' => 'mine' }).first).to eq("#{all}[]\n")
    expect(packed('--env=.env', 'server', 'x', env: { 'THREE' => 'mine' }).first).to eq("#{all}[\"x\"]\n")
    expect(packed(env: { 'THREE' => 'mine', 'RB2C_ENV' => '.env' }).first).to eq("#{all}[]\n")
    expect(packed('--env', 'nothing').first).to match(/\Arb2c: --env: No such file or directory.*nothing\n\z/)
  end

  it 'compiles all the Ruby of the app, and leaves what is not Ruby' do
    File.write("#{app}/root.rb", 'def total(n) = n.times.sum { |i| i }')
    File.write("#{app}/lib/template.rb", 'class <%= name %>')

    titles = pack(command: ['bin/server']).unit.entries.keys.map(&:title)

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
    pack(command: ['bin/server'], home: "#{app}/vendor/mine")

    expect(packed.first).to eq("#{rake.version}\nvendor/find\n")
  end

  it 'says before the build that a command or a folder is wrong' do
    folders = ['..', '/tmp', 'versions/a', 'config.ru'].map { { command: ['bin/server'], volumes: [it] } }
    wrong = [{ command: ['bin/nothing'] }, {}, *folders]

    wrong.each do |options|
      FileUtils.rm_rf("#{@folder}/work")
      expect { pack(**options) }.to raise_error(RB2C::Error, /command|volume/)
    end
  end

  it 'has the gems of all the groups, and says it when BUNDLE_WITHOUT left out one that the app needs' do
    File.write("#{app}/Gemfile", "\ngroup(:development) { gem 'json', require: 'json/nothing' }\n", mode: 'a')
    File.write("#{app}/bin/server", "require 'bundler/setup'\nBundler.require(ENV['GROUP'])\nputs JSON::VERSION")
    pack(command: ['bin/server'])
    expect(packed(env: { 'GROUP' => 'development' }).first).to include('GemRequireError', 'json/nothing')

    FileUtils.rm_rf("#{@folder}/work")
    pack(command: ['bin/server'], without: 'development:test')
    expect(packed(env: { 'GROUP' => 'development' }).first).to match(/\Arb2c: the app asks for its gems of dev.*\n\z/)
  end

  it 'says that a gem of --gem is not there' do
    expect { pack(command: ['bin/server'], gems: ['nothing']) }.to raise_error(RB2C::Error, /--gem nothing: it is not/)
  end

  it 'runs a command of a gem, and says when there is none' do
    pack(command: ['bin/server'])

    expect(packed('rake', '--version').first).to start_with('rake, version')
    expect(packed('nothing')).to match([a_string_including('no command `nothing`'), have_attributes(success?: false)])
  end

  it 'says that a file is damaged' do
    pack(command: ['bin/server'])
    path = "#{@folder}/packed"
    File.open(path, 'r+b') { |file| file.seek(File.size(path) / 2) && file.write("\0" * 4096) }

    expect(packed).to match([a_string_including('damaged'), have_attributes(success?: false)])
  end

  it 'gives RB2CMAXPROCS to Ruby, as the number of Ractors that run at the same time' do
    File.write("#{app}/bin/server", "p ENV.fetch('RUBY_MAX_CPU', nil)\n")
    pack(command: ['bin/server'])

    expect([packed.first, packed(env: { 'RB2CMAXPROCS' => '2' }).first]).to eq(["nil\n", "\"2\"\n"])
  end

  it 'has YJIT on, and RUBY_YJIT_ENABLE=0 turns it off' do
    File.write("#{app}/bin/server", 'p RubyVM::YJIT.enabled?')
    pack(command: ['bin/server'])

    expect([{}, { 'RUBY_YJIT_ENABLE' => '0' }].map { packed(env: it).first }).to eq(["true\n", "false\n"])
  end

  it 'says that Ruby cannot start in a folder with a space' do
    pack(command: ['bin/server'])

    expect(packed(env: { 'RB2C_DATA' => "#{@folder}/a b" }).first).to match(/a b.* has a space.*Set RB2C_DATA/)
  end

  # Only the system may be there: nothing of Homebrew, and nothing of the Ruby that made it.
  it 'needs no library of the machine', :mac do
    pack(command: ['bin/server'])
    packed
    files = Dir["#{@folder}/packed.data/versions/*/**/*"].select { RB2C::MachO.file?(it) }
    needs = files.flat_map { RB2C::MachO.new(it).needs.map(&:text) }.uniq

    expect(needs).to include('@executable_path/../lib/libruby.4.1.dylib').or include(start_with('/usr/lib/'))
    expect(needs.grep_v(%r{\A(/usr/lib/|/System/|@)})).to eq([])
    expect(system('codesign', '-v', '--strict', "#{@folder}/packed")).to be(true)
  end

  it 'gives a tool all its arguments' do
    File.delete("#{app}/config.ru")
    File.write("#{app}/bin/tool", "p ARGV, Dir.pwd == '#{File.realpath(@folder)}'\n")
    pack(command: ['bin/tool'])

    expect(packed('rake', '-x').first).to eq(%(["rake", "-x"]\ntrue\n))
  end
end

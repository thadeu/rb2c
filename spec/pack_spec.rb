# frozen_string_literal: true

require 'fileutils'
require 'json'

# The secrets are made here, so that no key is in the repository.
RSpec.describe RB2C::Packer, :linux do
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
  def pack(home: nil, **)
    env = { 'BUNDLE_GEMFILE' => "#{app}/Gemfile" }
    env.merge!('GEM_HOME' => home, 'GEM_PATH' => home) if home
    output, status = Bundler.with_unbundled_env { Open3.capture2e(env, 'bundle', 'lock', '--local', chdir: app) }
    raise output unless status.success?

    packer = described_class.new(app, "#{@folder}/work", **)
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
      'env' => 'production', 'secrets' => ['.env', 'config/public.pem']
    )
    expect(packer.secrets).to eq(['.env'])
    expect(Dir.children("#{@folder}/packed.data")).to include('storage', 'versions')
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

  it 'keeps the folders of --keep between two versions, and takes --env' do
    FileUtils.mkdir_p("#{app}/public/uploads")
    File.write("#{app}/public/uploads/old", 'of the developer')
    File.write("#{app}/bin/server", <<~RUBY)
      File.write('public/uploads/file', ENV.fetch('COLOR'), mode: 'a')
      puts Dir.children('public/uploads'), File.read('public/uploads/file')
    RUBY
    pack(command: ['bin/server'], keep: ['public/uploads/'], env: { 'COLOR' => 'red' })
    first = packed.first
    File.write("#{app}/new", 'another version')
    FileUtils.rm_rf("#{@folder}/work")
    pack(command: ['bin/server'], keep: ['public/uploads'], env: { 'COLOR' => 'red' })

    expect([first, packed(env: { 'COLOR' => 'blue' }).first]).to eq(["file\nred\n", "file\nredblue\n"])
    expect(Dir.children("#{@folder}/packed.data/versions").size).to eq(2)
  end

  it 'does not put the last pack, its data and its own work into the new one' do
    File.write("#{app}/bin/server", "puts Dir['**/*'].grep_v(/vendor|bin|lib|config|Gemfile/)")
    @folder = app
    sizes = Array.new(2) do
      FileUtils.rm_rf("#{app}/work")
      pack(command: ['bin/server'])
      expect(packed.first.split - ['storage', 'log', 'tmp']).to all(start_with('tmp/'))

      File.size("#{app}/packed")
    end

    expect(sizes.max - sizes.min).to be < 1_000

    # One with another name can be there on purpose, so it goes in, and the build says it
    File.rename("#{app}/packed", "#{app}/other")
    FileUtils.rm_rf("#{app}/work")
    expect(pack(command: ['bin/server']).packs).to eq(['other'])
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
    folders = ['..', '/tmp', 'versions/a', 'config.ru'].map { { command: ['bin/server'], keep: [it] } }
    wrong = [{ command: ['bin/nothing'] }, {}, *folders]

    wrong.each do |options|
      FileUtils.rm_rf("#{@folder}/work")
      expect { pack(**options) }.to raise_error(RB2C::Error, /command|--keep/)
    end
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

  it 'gives a tool all its arguments' do
    File.delete("#{app}/config.ru")
    File.write("#{app}/bin/tool", "p ARGV, Dir.pwd == '#{File.realpath(@folder)}'\n")
    pack(command: ['bin/tool'])

    expect(packed('rake', '-x').first).to eq(%(["rake", "-x"]\ntrue\n))
  end
end

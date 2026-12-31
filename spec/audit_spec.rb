# frozen_string_literal: true

require 'fileutils'

RSpec.describe RB2C::Audit do
  around do |example|
    Dir.mktmpdir do |folder|
      @app = folder
      example.run
    end
  end

  def write(files)
    files.each do |path, text|
      FileUtils.mkdir_p(File.dirname("#{@app}/#{path}"))
      File.binwrite("#{@app}/#{path}", text)
    end
  end

  def audit(**) = described_class.new(@app, **)
  def found(**) = audit(**).findings.to_h { [it.path, it.line || (it.tip ? :tip : :stop)] }

  it 'finds secrets, and what is not for running' do
    write('.env' => 'A=1', '.env.example' => 'A=', 'config/master.key' => 'x', 'spec/fixtures/.env' => 'A=1',
          'keys/private.pem' => '-----BEGIN PRIVATE KEY-----', 'keys/public.pem' => '-----BEGIN PUBLIC KEY-----',
          'lib/spec/app.rb' => '')

    expect(found).to eq(
      '.env' => '/.env', 'config/master.key' => '/config/master.key', 'keys/private.pem' => '/keys/private.pem',
      'spec' => '/spec/'
    )
  end

  it 'does not count a pack and its data, which never go into another one' do
    name = File.basename(@app)
    write(name => "text#{RB2C::Archive::MAGIC}", 'other' => "\xCF\xFA\xED\xFE__RB2C\0 and more",
          "#{name}.data/versions/1/keep" => '', 'other.data/versions/1/keep' => '', 'my.data/a' => '')
    File.chmod(0o755, "#{@app}/#{name}", "#{@app}/other")
    contents = RB2C::Contents.new(@app).each.map { |path, _| path }

    expect(found).to eq({})
    expect(contents).to contain_exactly('my.data', 'my.data/a')
  end

  it 'does not see a file that another build is writing' do
    write('shop-linux-amd64.rb2c-part' => 'half', 'main.rb' => '')

    expect(RB2C::Contents.new(@app).each.map { |path, _| path }).to eq(['main.rb'])
  end

  it 'fixes with lines in .rb2cignore, keeps the ones that are there, and then finds nothing' do
    write('.env' => 'A=1', 'test/a.rb' => '', 'docs/a.md' => '', '.rb2cignore' => 'docs')
    added = audit.fix(audit.findings)

    expect(added).to eq(['/.env', '/test/'])
    expect(File.read("#{@app}/.rb2cignore")).to eq("docs\n/.env\n/test/\n")
    expect(File.read("#{@app}/.env")).to eq('A=1')
    expect([found, audit.fix(audit.findings)]).to eq([{}, []])
  end

  it 'writes the first .rb2cignore of an app, and never changes the one that is there' do
    write('.env' => 'A=1', 'spec/a.rb' => '')
    expect(audit.first_fix).to eq([])

    write('Gemfile' => '')
    expect(audit.first_fix).to eq(['/.env', '/spec/'])

    write('config/master.key' => 'x')
    expect(audit.first_fix).to eq([])
    expect(File.read("#{@app}/.rb2cignore").lines.drop(1)).to eq(["/.env\n", "/spec/\n"])
  end

  it 'says which line does nothing, but not for what git leaves out too' do
    write('.gitignore' => "/shop\n", '.rb2cignore' => "dcos\n/shop\n/.env\nnode_modules\n", 'docs/a.md' => '')

    expect(audit.findings.select(&:tip).map(&:why)).to eq(['nothing is like `dcos`'])
  end

  it 'finds a command that is not there' do
    write('config.ru' => '')
    expect(found).to eq('.rb2c' => :stop)

    write('exe/tool' => '')
    expect([found(command: ['exe/tool']), found(command: ['exe/other'])]).to eq([{}, { 'exe/other' => :stop }])

    write('.rb2c' => 'command: exe/tool')
    expect([found, found(command: ['exe/other'])]).to eq([{}, { 'exe/other' => :stop }])
  end

  it 'finds the database of a developer, and not one of the app, or one that stays' do
    write('.gitignore' => "/storage/*\n!/storage/.keep\n*.db\n", 'storage/development.sqlite3-wal' => 'x',
          'data/cities.sqlite3' => 'x', 'test.db' => 'x', 'storage/.keep' => '')
    expect(found.values).to eq(['/storage/development.sqlite3-wal', '/test.db'])

    write('.rb2c' => 'volumes: [./storage/]')
    expect(found).to eq('test.db' => '/test.db')
  end

  it 'says why the gems are not ready' do
    write('Gemfile' => "gem 'nothing_like_this'\n")
    findings = Bundler.with_unbundled_env do
      ENV.delete('BUNDLE_GEMFILE')

      audit.findings
    end

    expect(findings.map(&:why)).to match([/the gems are not ready: .*nothing_like_this/])

    allow(Open3).to receive(:capture3).and_raise(Errno::ENOENT)
    expect(audit.findings.map(&:why)).to match([/\Athe gems are not ready: there is no Ruby here.*rb2c build --docker/])
  end

  it 'names two gems, and not all of them' do
    write('Gemfile' => '')
    text = "ruby survey.rb: failed\n/a/definition.rb:835:in 'Bundler::Definition#materialize': Could not find " \
           "rails-8.1.4, puma-8.2.1, rack-3.2.9, mail-2.9.1 in locally installed gems (Bundler::GemNotFound)\n"
    one = audit
    allow(one).to receive(:run).and_return("4.1.0\n")
    allow(one).to receive(:run).with('ruby', /survey/, any_args).and_raise(RB2C::Error, text)

    expect(one.findings.map(&:why))
      .to eq(['the gems are not ready: rails-8.1.4, puma-8.2.1 and 2 more not found. Run `bundle install`'])
  end

  it 'does not look at the gems with a Ruby that cannot make a pack' do
    write('Gemfile' => "gem 'nothing_like_this'\n")
    allow(Open3).to receive(:capture3).and_return(["3.4.9\n", '', instance_double(Process::Status, success?: true)])

    expect(audit.findings.map { [it.tip, it.why] })
      .to match([[true, /\Anot checked: a pack needs Ruby 4.0 or newer, and `ruby` here is 3.4.9/]])
  end

  it 'ends with an error only when there is a problem, so a CI can use it' do
    write('app.rb' => 'puts 1', '.env' => 'A=1')
    runs = [[], ['--fix'], []].map { |more| ruby(Helpers::EXE, 'audit', @app, *more) }

    expect(runs.map { |_, status| status.exitstatus }).to eq([1, 0, 0])
    expect(runs.map(&:first)).to match([/fix  .env: a secret/, %r{added to .rb2cignore: /.env}, /no problems/])
  end
end

# frozen_string_literal: true

RSpec.describe 'rb2c build of a script' do
  around do |example|
    Dir.mktmpdir do |folder|
      @folder = File.realpath(folder)
      example.run
    end
  end

  def write(files)
    files.each do |path, text|
      FileUtils.mkdir_p(File.dirname("#{@folder}/blog/#{path}"))
      File.write("#{@folder}/blog/#{path}", text)
    end
  end

  def script(name = 'main.rb') = RB2C::Packer::Script.new("#{@folder}/blog/#{name}")

  # Builds the script, takes its folder away, and runs the pack with nothing of the machine.
  def run_pack(*, name: 'main.rb')
    output, status = Bundler.with_unbundled_env do
      Open3.capture2e(RbConfig.ruby, Helpers::EXE, 'build', '-v', "#{@folder}/blog/#{name}", "#{@folder}/packed")
    end
    raise output unless status.success?

    File.rename("#{@folder}/blog", "#{@folder}/gone")
    clean = { 'PATH' => '/usr/bin:/bin', 'HOME' => @folder }

    [output, Open3.capture2e(clean, "#{@folder}/packed", *, chdir: '/', unsetenv_others: true).first]
  end

  it 'takes the files that it requires, and leaves the rest of the folder' do
    write('main.rb' => "require 'yaml'\nrequire_relative 'lib/post'\nputs Post.new.to_yaml, ARGV if __FILE__ == $0",
          'lib/post.rb' => "require_relative 'title'\nPost = Title\n",
          'lib/title.rb' => 'class Title; end', 'big.bin' => 'x' * 100, '.env' => 'SECRET=1')
    built, output = run_pack('a')

    expect(built).to include("inside: main.rb lib/post.rb lib/title.rb\n").and not_include('secrets')
    expect(output).to eq("--- !ruby/object:Title {}\na\n")
    expect(Dir["#{@folder}/.cache/**/big.bin"]).to eq([])
  end

  it 'makes the folder of the new file, as a Dockerfile needs' do
    write('main.rb' => 'puts 1')
    output, status = Bundler.with_unbundled_env do
      Open3.capture2e(RbConfig.ruby, Helpers::EXE, 'build', "#{@folder}/blog/main.rb", "#{@folder}/out/bin/packed")
    end

    expect(output).to include('packed')
    expect(status).to be_success
    expect(File).to be_executable("#{@folder}/out/bin/packed")
  end

  it 'takes all of the folder when the code uses it' do
    write('main.rb' => <<~'RUBY', 'plugins/one.rb' => 'PLUGIN = 1', 'a.css' => 'body {}')
      Dir["#{__dir__}/plugins/*.rb"].each { require it }
      puts File.read("#{__dir__}/a.css"), PLUGIN
    RUBY
    built, output = run_pack

    expect(built).to match(/inside: all of .*blog, because main\.rb:1 uses __dir__/)
    expect(output).to eq("body {}\n1\n")
  end

  it 'takes the gems that it requires, with no Gemfile' do
    write('main.rb' => "require 'rake'\nputs Rake::VERSION")
    _, output = run_pack

    expect(output).to start_with(Gem.loaded_specs.fetch('rake').version.to_s)
    expect(Dir["#{@folder}/.cache/**/gems/gems/*"].map { File.basename(it) }).to all(start_with('rake-'))
  end

  it 'finds the folder of a script that requires a file above it' do
    write('bin/tool.rb' => "require_relative '../lib/post'\nputs POST", 'lib/post.rb' => 'POST = 5')

    expect(script('bin/tool.rb')).to have_attributes(root: "#{@folder}/blog", files: ['bin/tool.rb', 'lib/post.rb'])
    expect(run_pack(name: 'bin/tool.rb').last).to eq("5\n")
  end

  it 'knows the ways to use the folder' do
    uses = { '__dir__' => '__dir__', 'File.read(__FILE__)' => '__FILE__', 'load "a.rb"' => 'load',
             'require name' => 'require with an expression',
             'require_relative "a" + b' => 'require_relative with an expression',
             'require "./a"' => "require './a'", 'autoload :A, "./a"' => "autoload './a'", 'File.dirname($0)' => '$0', }
    others = ['puts $0', 'main if __FILE__ == $0', 'main if $PROGRAM_NAME == __FILE__', 'File.read("data.txt")',
              'x.load', 'require "json"',].to_h { [it, nil] }

    found = { **uses, **others }.to_h do |code, _|
      write('main.rb' => code)

      [code, script.reason&.delete_prefix('main.rb:1 uses ')]
    end

    expect(found).to eq({ **uses, **others })
  end

  it 'takes all of the folder of a Gemfile, and never all of the home' do
    write('main.rb' => '__dir__', 'Gemfile' => '')
    expect(script.reason).to eq('it has a Gemfile')

    stub_const('ENV', { 'HOME' => "#{@folder}/blog" })
    expect { script }.to raise_error(RB2C::Error, /own folder/)
  end

  it 'finds the Gemfile above it, but not the one of the home' do
    write('cmd/api/main.rb' => "require_relative '../../a'", 'a.rb' => '', 'Gemfile' => '')
    expect(script('cmd/api/main.rb')).to have_attributes(root: "#{@folder}/blog", name: 'cmd/api/main.rb', files: nil)

    stub_const('ENV', { 'HOME' => "#{@folder}/blog" })
    expect(script('cmd/api/main.rb')).to have_attributes(name: 'cmd/api/main.rb', files: ['cmd/api/main.rb', 'a.rb'])
  end

  it 'says that a file is outside of the folder of the Gemfile' do
    write('api/main.rb' => "require_relative '../a'", 'a.rb' => '', 'api/Gemfile' => '')

    expect { script('api/main.rb') }.to raise_error(RB2C::Error, %r{blog/a.rb is outside of .*blog/api, the folder of})
  end

  it 'reads files that require each other once' do
    write('main.rb' => "require_relative 'a'", 'a.rb' => "require_relative 'main'\nrequire_relative 'missing'")

    expect(script.files).to eq(['main.rb', 'a.rb'])
  end

  it 'needs Ruby 4.0 or newer, and says it before it does anything' do
    write('main.rb' => 'puts 1', 'bin/ruby' => "#!/bin/sh\necho $OLD\n")
    File.chmod(0o755, "#{@folder}/blog/bin/ruby")

    build = lambda do |old|
      env = { 'PATH' => "#{@folder}/blog/bin:#{ENV.fetch('PATH')}", 'OLD' => old }
      Open3.capture2e(env, RbConfig.ruby, Helpers::EXE, 'build', "#{@folder}/blog/main.rb", "#{@folder}/packed").first
    end

    expect(['2.7.8', '3.4.13'].map(&build))
      .to match([/needs Ruby 4.0 or newer, and `ruby` here is 2.7.8. .*--docker/, /`ruby` here is 3.4.13/])
    expect(['4.0.0', '4.10.0', '5.0.0'].map(&build)).to all(not_include('or newer'))
    expect(File.exist?("#{@folder}/packed")).to be(false)
  end
end

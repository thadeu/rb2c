# frozen_string_literal: true

require 'fileutils'
require 'json'

# Preload moves Ruby's stdlib folders after the gems, also for a Ruby built with --enable-load-relative.
RSpec.describe 'preload.rb' do
  let(:source) { File.expand_path('../lib/rb2c/inside/preload.rb', __dir__) }

  def run_preload(root, initial, ours)
    script = [
      "require 'json'",
      "$LOAD_PATH.replace(#{initial.inspect})",
      "load '#{root}/preload.rb'",
      'puts JSON.generate($LOAD_PATH)',
    ].join('; ')

    output, status = Open3.capture2e({ 'RUBYLIB' => ours.join(':') }, RbConfig.ruby, '-W0', '-e', script)
    raise output unless status.success?

    JSON.parse(output).map { it.gsub(root, 'ROOT') }
  end

  def preload(paths, prefix: '/built/lib/ruby')
    Dir.mktmpdir do |root|
      FileUtils.cp(source, "#{root}/preload.rb")
      File.write("#{root}/prefix", prefix)

      ours = ["#{root}/ruby/lib/ruby/4.0.0", "#{root}/ruby/lib/ruby/4.0.0/x86_64-linux"]

      run_preload(root, ours + paths.map { it.gsub('ROOT', root) }, ours)
    end
  end

  it 'moves the folders from where Ruby was built to the pack' do
    loaded = preload(['/built/lib/ruby/site_ruby/4.0.0', '/built/lib/ruby/4.0.0', '/built/lib/ruby/4.0.0/x86_64-linux'])

    expect(loaded).to eq(
      ['ROOT/ruby/lib/ruby/site_ruby/4.0.0', 'ROOT/ruby/lib/ruby/4.0.0', 'ROOT/ruby/lib/ruby/4.0.0/x86_64-linux']
    )
  end

  # On Linux, a static Ruby built with --enable-load-relative resolves /proc/self/exe to ROOT/lib/ld.so, so its
  # built-in paths start at ROOT/lib/ruby instead of ROOT/ruby/lib/ruby.
  it 'moves the folders of a static --enable-load-relative Ruby on Linux' do
    loaded = preload(['ROOT/lib/ruby/site_ruby/4.0.0', 'ROOT/lib/ruby/4.0.0', 'ROOT/lib/ruby/4.0.0/x86_64-linux'])

    expect(loaded).to eq(
      ['ROOT/ruby/lib/ruby/site_ruby/4.0.0', 'ROOT/ruby/lib/ruby/4.0.0', 'ROOT/ruby/lib/ruby/4.0.0/x86_64-linux']
    )
  end

  it 'keeps the folders when a --enable-load-relative Ruby already points at the pack' do
    loaded = preload(
      ['ROOT/ruby/lib/ruby/site_ruby/4.0.0', 'ROOT/ruby/lib/ruby/4.0.0', 'ROOT/ruby/lib/ruby/4.0.0/x86_64-linux']
    )

    expect(loaded).to eq(
      ['ROOT/ruby/lib/ruby/site_ruby/4.0.0', 'ROOT/ruby/lib/ruby/4.0.0', 'ROOT/ruby/lib/ruby/4.0.0/x86_64-linux']
    )
  end

  it 'keeps the stdlib folders at the end when the built-in prefix is something else, such as lib64' do
    loaded = preload(
      ['ROOT/lib/lib64/ruby/site_ruby/4.0.0', 'ROOT/lib/lib64/ruby/4.0.0'],
      prefix: '/built/lib64/ruby'
    )

    expect(loaded).to eq(
      ['ROOT/lib/lib64/ruby/site_ruby/4.0.0', 'ROOT/lib/lib64/ruby/4.0.0',
       'ROOT/ruby/lib/ruby/4.0.0', 'ROOT/ruby/lib/ruby/4.0.0/x86_64-linux',]
    )
  end
end

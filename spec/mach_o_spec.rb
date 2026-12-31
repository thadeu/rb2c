# frozen_string_literal: true

require 'rbconfig'

RSpec.describe RB2C::Packer::MachO, :mac do
  # Not an `around`, that also runs for a spec that this machine skips.
  before do
    @folder = Dir.mktmpdir
    @path = "#{@folder}/etc.bundle"
    FileUtils.cp("#{RbConfig::CONFIG['rubyarchdir']}/etc.bundle", @path)
  end

  after { FileUtils.rm_rf(@folder) if @folder }

  def needs = described_class.new(@path).needs.map(&:text)

  # The files of Homebrew are only for reading.
  it 'changes the name of a library, also in a file that nobody can write' do
    File.chmod(0o444, @path)
    described_class.new(@path).rename('/usr/lib/libSystem.B.dylib' => '/short')

    expect(needs).to include('/short').and not_include('/usr/lib/libSystem.B.dylib')
  end

  it 'also has a way for a name that is longer than the old one' do
    long = "/usr/lib/#{'x' * 60}.dylib"
    described_class.new(@path).rename('/usr/lib/libSystem.B.dylib' => long)

    expect(needs).to include(long)
  end

  it 'knows what is a program, and the macOS that it needs' do
    expect([@path, __FILE__].map { described_class.file?(it) }).to eq([true, false])
    expect(described_class.new(@path).oldest).to match(/\A\d+\.\d+\z/)
  end
end

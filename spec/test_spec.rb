# frozen_string_literal: true

RSpec.describe 'rb2c test' do
  around do |example|
    Dir.mktmpdir do |folder|
      @folder = folder
      write('lib/price.rb' => <<~RUBY)
        class Price
          def self.total(n) = n.times.sum { |i| i * i }

          def self.line = __LINE__
        end
      RUBY
      example.run
    end
  end

  def write(files)
    files.each do |path, text|
      FileUtils.mkdir_p(File.dirname("#{@folder}/#{path}"))
      File.write("#{@folder}/#{path}", text)
    end
  end

  def run_tests(*)
    Bundler.with_unbundled_env { Open3.capture2e(RbConfig.ruby, Helpers::EXE, 'test', *, chdir: @folder) }
  end

  it 'runs the specs with the methods in C, and does not change the files' do
    before = File.read("#{@folder}/lib/price.rb")
    write('spec/price_spec.rb' => <<~RUBY)
      require_relative '../lib/price'

      RSpec.describe Price do
        it('is in C') { expect([Price.total(10), Price.method(:total).source_location]).to eq([285, nil]) }
        it('has its lines') { expect(Price.line).to eq(4) }
      end
    RUBY
    output, status = run_tests('./...')

    expect(output).to include('1 method in C', '2 examples, 0 failures')
    expect(status).to be_success
    expect(File.read("#{@folder}/lib/price.rb")).to eq(before)
  end

  it 'takes a file of test/, and gives the exit code of the tests' do
    write('test/price_test.rb' => "require 'price'\nputs Price.total(10)\nexit 7")
    output, status = run_tests('test/price_test.rb')

    expect([output, status.exitstatus]).to eq(["1 method in C\n285\n", 7])
  end

  # As Bootsnap does it.
  it 'stays before another one that gives Ruby the text of a file' do
    write('test/cache.rb' => <<~RUBY)
      cache = Module.new { def load_iseq(path) = RubyVM::InstructionSequence.compile_file(path) }
      RubyVM::InstructionSequence.singleton_class.prepend(cache)
      require 'price'
      p Price.method(:total).source_location
    RUBY

    expect(run_tests('test/cache.rb').first).to eq("1 method in C\nnil\n")
  end

  it 'says which file with a method in C no test loads' do
    write('test/other.rb' => 'puts 1')

    expect(run_tests('test/other.rb').first).to eq("1 method in C\n1\nthe tests did not load: lib/price.rb\n")
  end

  it 'says that there are no tests' do
    expect(run_tests.first).to eq("rb2c: there is no folder `spec` or `test` here\n")
  end
end

# frozen_string_literal: true

require 'json'

RSpec.describe 'rb2c build --static', :linux, :runtime do
  around do |example|
    Dir.mktmpdir do |folder|
      @folder = folder
      example.run
    end
  end

  def build(app)
    command = [RbConfig.ruby, Helpers::EXE, 'build', '-v', '--static', '-o', "#{@folder}/app", app]
    output, status = Open3.capture2e(*command)
    raise output unless status.success?

    output
  end

  it 'makes one file, with its libraries and its arguments, that needs no Ruby' do
    expect(build("#{Helpers::FIXTURES}/hello/app.rb")).to include('in C: Numbers.squares')

    # With nothing of the machine: no PATH, no variables, and another folder
    output, status = Open3.capture2e({}, "#{@folder}/app", 'a', '--b', unsetenv_others: true, chdir: '/')

    expect(status).to be_success
    expect(JSON.parse(output)).to eq('sum' => 385, 'args' => ['a', '--b'], 'c' => true)
  end

  it 'has YJIT on, and RUBY_YJIT_ENABLE=0 turns it off' do
    File.write("#{@folder}/jit.rb", 'p RubyVM::YJIT.enabled?')
    build("#{@folder}/jit.rb")
    answers = [{}, { 'RUBY_YJIT_ENABLE' => '0' }].map { Open3.capture2e(it, "#{@folder}/app").first }

    expect(answers).to eq(["true\n", "false\n"])
  end

  it 'has Ract' do
    File.write("#{@folder}/ract.rb", "require 'ract'\nn = 21\np Ract.go { n * 2 }.value")
    build("#{@folder}/ract.rb")

    expect(Open3.capture2e("#{@folder}/app").first).to eq("42\n")
  end

  it 'opens no file of an installed Ruby' do
    build("#{Helpers::FIXTURES}/hello/app.rb")
    File.write("#{@folder}/loaded.rb", "require 'json'\nputs $LOADED_FEATURES, $LOAD_PATH\n")
    build("#{@folder}/loaded.rb")

    output, = Open3.capture2e("#{@folder}/app")

    expect(output).to include('/rb2c/lib/json.rb')
    expect(output).not_to match(%r{^/(usr|opt)/})
  end

  it 'gives the exit status and the line of an error' do
    File.write("#{@folder}/bad.rb", "def total(n) = n.times { |i| i }\n\nraise 'no' if total(2) == 2\n")
    build("#{@folder}/bad.rb")

    output, status = Open3.capture2e("#{@folder}/app")

    expect([status.exitstatus, output]).to match([1, %r{/rb2c/app/main\.rb:3:in .*no \(RuntimeError\)}])
  end
end

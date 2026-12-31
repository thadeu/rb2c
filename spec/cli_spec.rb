# frozen_string_literal: true

RSpec.describe 'rb2c' do
  def rb2c(*) = ruby(Helpers::EXE, *)

  it 'explains an option that check does not have' do
    expect(rb2c('check', '--why').first).to eq("rb2c: check has no option --why. It has --all\n")
  end

  it 'prints the C' do
    output, = rb2c('c', "#{Helpers::FIXTURES}/hello/lib/numbers.rb")

    expect(output).to include('/* Numbers.squares (int) -> int */')
  end

  it 'takes the folder where it runs, and its name', :linux do
    Dir.mktmpdir do |folder|
      FileUtils.mkdir_p("#{folder}/shop/exe")
      File.write("#{folder}/shop/exe/tool", "puts 'it works'")

      runs = [['audit'], ['build'], ['build', '.'], ['build', '.', 'other']].map do |args|
        Bundler.with_unbundled_env do
          Open3.capture2e(RbConfig.ruby, Helpers::EXE, *args, '--command', 'exe/tool', chdir: "#{folder}/shop")
        end
      end

      expect(runs.map { |_, status| status.exitstatus }).to eq([0, 0, 0, 0])
      expect(runs.map { |output, _| output[/^  (\w+): [\d.]+ MB/, 1] }).to eq([nil, 'shop', 'shop', 'other'])
      expect(Open3.capture2e({ 'HOME' => folder }, "#{folder}/shop/shop").first).to eq("it works\n")
    end
  end

  it 'says what a folder needs, when it is not a Rails app', :linux do
    Dir.mktmpdir do |folder|
      output, = Open3.capture2e(RbConfig.ruby, Helpers::EXE, 'build', chdir: folder)

      expect(output).to eq("rb2c: this folder has no bin/rails: say what to run, as in --command exe/tool\n")
    end
  end

  it 'explains a wrong command, a missing file and a missing argument' do
    answers = [['fly'], ['check', 'nothing.rb'], ['c'], ['ext']].map { |args| rb2c(*args) }

    expect(answers.map { |_, status| status.exitstatus }).to all(eq(1))
    expect(answers.map(&:first)).to all(match(/\Arb2c: /))
  end
end

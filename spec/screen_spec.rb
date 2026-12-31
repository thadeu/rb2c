# frozen_string_literal: true

require 'pty'
require 'rb2c/help'

RSpec.describe RB2C::Screen do
  # What a person sees in a terminal.
  def terminal(*command, env: {})
    text = +''

    PTY.spawn({ 'TERM' => 'xterm', 'NO_COLOR' => nil }.merge(env), RbConfig.ruby, '-W0', *command) do |output, _, _|
      loop { text << output.readpartial(4096) }
    rescue EOFError, Errno::EIO
      break
    end

    text.force_encoding('UTF-8')
  end

  let(:code) { "require 'rb2c/screen'; RB2C::Screen.spin('gems') { sleep 0.3 }; puts RB2C::Screen.done('ok')" }
  let(:command) { ["-I#{File.expand_path('../lib', __dir__)}", '-e', code] }

  it 'turns a yellow ball in a terminal, and takes it away at the end' do
    text = terminal(*command)

    expect(text).to include("\e[33m◐\e[0m gems", "\e[33m◓\e[0m gems")
    expect(text).to end_with("\r\e[K\e[32m✓\e[0m ok\r\n")
  end

  it 'prints only text for another program, and with NO_COLOR' do
    expect(ruby(*command).first).to eq("ok\n")
    expect(terminal(*command, env: { 'NO_COLOR' => '1' })).to eq("ok\r\n")
  end

  it 'has a help for each command, and no line is wider than a terminal' do
    texts = [RB2C::Help::MAIN, *RB2C::Help::COMMANDS.values]

    expect(texts.flat_map(&:lines).map { it.chomp.size }.max).to be <= 80
    expect(RB2C::CLI::COMMANDS.keys - RB2C::Help::COMMANDS.keys).to eq([])
  end
end

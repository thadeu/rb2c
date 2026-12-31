# frozen_string_literal: true

require 'pty'
require 'rb2c/tui/help'

RSpec.describe RB2C::TUI::Screen do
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

  let(:code) { "require 'rb2c/tui/screen'; RB2C::TUI::Screen.spin('gems') { sleep 0.3 }; puts RB2C::TUI::Screen.done('ok')" }
  let(:command) { ["-I#{File.expand_path('../lib', __dir__)}", '-e', code] }

  it 'turns a yellow ball in a terminal, and takes it away at the end' do
    text = terminal(*command)

    expect(text).to include("\e[33m◐\e[0m gems \e[90m0.0s", "\e[33m◓\e[0m gems \e[90m0.1s")
    expect(text).to end_with("\r\e[K\e[32m✓\e[0m ok\r\n")
  end

  it 'says for how long it works' do
    times = [0.04, 59.94, 60, 725.9].map { described_class.send(:clock, it) }

    expect(times).to eq(['0.0s', '59.9s', '1m00s', '12m05s'])
  end

  it 'prints only text for another program, and with NO_COLOR' do
    expect(ruby(*command).first).to eq("ok\n")
    expect(terminal(*command, env: { 'NO_COLOR' => '1' })).to eq("ok\r\n")
  end

  it 'has a help for each command, and no line is wider than a terminal' do
    texts = [RB2C::TUI::Help::MAIN, *RB2C::TUI::Help::COMMANDS.values]

    expect(texts.flat_map(&:lines).map { it.chomp.size }.max).to be <= 80
    expect(RB2C::CLI::COMMANDS.keys - RB2C::TUI::Help::COMMANDS.keys).to eq([])
  end
end

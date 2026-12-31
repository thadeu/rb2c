# frozen_string_literal: true

require 'rb2c/config'

RSpec.describe RB2C::Config do
  def config(text = nil)
    Dir.mktmpdir do |folder|
      File.write("#{folder}/.rb2c", text) if text
      described_class.new(folder)
    end
  end

  it 'reads what an app runs, and the folders that it writes' do
    all = config("command: bin/rails server -b 0.0.0.0\nvolumes: [storage/, ./log]\n")

    expect([all.command, all.volumes]).to eq([['bin/rails', 'server', '-b', '0.0.0.0'], ['storage', 'log']])
    expect(['storage', '[storage]', "\n  - storage\n"].map { config("volumes: #{it}").volumes }).to all(eq(['storage']))
    expect(config('volumes: []').volumes).to eq([])

    empty = [nil, '', "# nothing\n", "command:\nvolumes:\n"].map { config(it) }
    expect(empty).to all(have_attributes(command: nil, volumes: []))
  end

  it 'gives way to what the person writes, and adds the folders' do
    file = config("command: puma\nvolumes: [data, log]")

    expect(file.fill(command: nil, volumes: [], trim: true))
      .to eq(command: ['puma'], volumes: ['data', 'log'], trim: true)
    expect(file.fill(command: ['rackup'], volumes: ['log', 'up']))
      .to eq(command: ['rackup'], volumes: ['data', 'log', 'up'])
  end

  it 'says what is wrong' do
    wrong = { 'puma' => /as `command: puma`/, 'volumes: ["storage:/data"]' => /pass only the folder of the app/,
              "env:\n  A: 1" => /not `env`. Variables come from outside/,
              'command: [puma]' => /is one line/, 'volumes: [1]' => /a list of folders/,
              'volumes: [..]' => /a folder of the app/,
              "volumes: [a\ncommand: b" => /\A\.rb2c: .*line \d/, 'command: 2026-01-01' => /\A\.rb2c: /, }

    wrong.each { |text, why| expect { config(text) }.to raise_error(RB2C::Error, why) }
  end
end

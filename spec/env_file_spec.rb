# frozen_string_literal: true

require 'rb2c/inside/env_file'

RSpec.describe RB2C::EnvFile do
  def read(text)
    Dir.mktmpdir do |folder|
      File.write("#{folder}/.env", text)
      described_class.read("#{folder}/.env")
    end
  end

  it 'reads what people write in a .env' do
    text = <<~'TEXT'
      # a comment

      PORT=3000
      export NAME = shop   # the name
      EMPTY=
      NOTHING= # nothing
      URL=postgres://me:a#b=c@host/db?x=1
      SPACES=two words
      RAW='${PORT} \n # as it is'
      TEXT="one\ntwo \"three\" # four"
      USES=http://localhost:${PORT}/
      KEY="first
      second"
    TEXT

    expect(read(text)).to eq(
      'PORT' => '3000', 'NAME' => 'shop', 'EMPTY' => '', 'NOTHING' => '', 'URL' => 'postgres://me:a#b=c@host/db?x=1',
      'SPACES' => 'two words', 'RAW' => '${PORT} \n # as it is', 'TEXT' => "one\ntwo \"three\" # four",
      'USES' => 'http://localhost:3000/', 'KEY' => "first\nsecond"
    )
    expect(read("A=1\r\nB=2")).to eq('A' => '1', 'B' => '2')
  end

  it 'says which line is wrong, and not what is in it' do
    expect { read("A=1\n\nmy secret\n") }.to raise_error(described_class::Wrong, /\.env:3: write it as KEY=value\z/)
    expect { read("A='1\n") }.to raise_error(described_class::Wrong, /\.env:1: /)
  end
end

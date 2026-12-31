# frozen_string_literal: true

require 'fileutils'
require 'rb2c/cli/check'

RSpec.describe RB2C::CLI::Check do
  around do |example|
    Dir.mktmpdir { |folder| Dir.chdir(folder) { example.run } }
  end

  def write(files)
    files.each do |path, text|
      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, text)
    end
  end

  def check(*paths, room: 120, **) = described_class.new(paths, **).write(room)

  it 'shows each method in one table, with the ones in C first' do
    write('app.rb' => "def name(x) = x.to_s\ndef total(n) = n.times.sum { it * 2 }\ndef add(a, b) = a + b\n")

    expect(check('app.rb')).to eq(<<~TEXT.chomp)
      ┌──────────────┬──────────┬─────────┬──────────────────────────────────────────────────┐
      │ Method       │ Where    │ Runs in │ Why                                              │
      ├──────────────┼──────────┼─────────┼──────────────────────────────────────────────────┤
      │ Object#total │ app.rb:2 │ C       │                                                  │
      │ Object#name  │ app.rb:1 │ Ruby    │ calls `to_s`                                     │
      │ Object#add   │ app.rb:3 │ Ruby    │ too small: it is in C only when other C calls it │
      └──────────────┴──────────┴─────────┴──────────────────────────────────────────────────┘

      1 of 3 methods go to C.
    TEXT
  end

  it 'puts a long reason on more lines, and loses no word' do
    write('app.rb' => "def add(a, b) = a + b\n")
    lines = check('app.rb', room: 64).lines(chomp: true)

    expect(lines.first(6).map(&:size).uniq.size).to eq(1)
    expect(lines.first.size).to be <= 64
    expect(lines.filter_map { it[/│ ([^│]*) │\z/, 1]&.strip }.drop(1).join(' ')).to eq(described_class::SMALL)
  end

  it 'leaves the files out when the terminal is narrow' do
    write('app/models/a_long_name_for_a_file.rb' => "def total(n) = n.times.sum { it * 2 }\n")

    expect(check('.')).to include('a_long_name_for_a_file.rb:1')
    expect(check('.', room: 70).lines.first.size).to be <= 70
    expect(check('.', room: 70)).to include('Object#total').and not_include('a_long_name')
  end

  it 'uses the words of Ruby for the reasons' do
    write('app.rb' => "def a(x) = @a = x\ndef b(x) = :b\ndef c(x) = @c ||= x\ndef d(x) = @@d\ndef e(x) = x.n += 1\n")

    expect(check('app.rb')).to include('changes an @variable', 'uses a symbol', 'reads a @@variable',
                                       'changes another object')
  end

  it 'counts the reasons when there are many methods, and --all shows each one' do
    names = Array.new(50) { "def name#{it}(x) = x.to_s\n" }
    write('app.rb' => "#{names.join}def total(n) = n.times.sum { it * 2 }\n")

    expect(check('app.rb')).to match(/Object#total +│ app.rb:51/).and match(/│ 50 +│ calls `...`/)
    expect(check('app.rb')).to end_with('1 of 51 methods go to C. `--all` shows each one.')
    expect(check('app.rb', all: true)).to include('Object#name49').and end_with("\n\n1 of 51 methods go to C.")
  end

  it 'takes the Ruby of a folder, without what stays out of the pack' do
    code = 'def total(n) = n.times.sum { it * 2 }'
    write('lib/a.rb' => code, 'spec/b.rb' => code, 'old/c.rb' => code, 'lib/template.rb' => '<%= name %>',
          '.rb2cignore' => '/old/')

    expect(check('.')).to include('lib/a.rb:1').and end_with("\n\n1 of 1 methods go to C.")
    expect(check('spec')).to include('spec/b.rb:1')
  end

  it 'says when there is nothing to look at' do
    expect(check('.')).to eq('there are no methods here')
  end
end

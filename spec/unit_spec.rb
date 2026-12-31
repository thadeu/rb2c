# frozen_string_literal: true

RSpec.describe RB2C::Compiler::Unit do
  describe 'what becomes C' do
    it 'a method with a loop' do
      expect(in_c('def total(n) = (1..n).sum { |i| i * i }')).to eq(['Object#total'])
    end

    it 'a method that calls itself' do
      expect(in_c('def fib(n) = n < 2 ? n : fib(n - 1) + fib(n - 2)')).to eq(['Object#fib'])
    end

    it 'a method that calls one with a loop' do
      code = <<~RUBY
        module Work
          def self.sum(n) = (1..n).sum { |i| i }
          def self.twice(n) = sum(n) * 2
        end
      RUBY

      expect(in_c(code)).to eq(['Work.sum', 'Work.twice'])
    end

    it 'methods of a class, of `class << self` and private ones' do
      code = <<~RUBY
        class Shape
          class << self
            def one(n) = n.times { |i| i }
          end

          private

          def two(n) = n.times { |i| i }
        end
      RUBY

      expect(in_c(code)).to eq(['Shape.one', 'Shape#two'])
    end
  end

  describe 'arguments' do
    {
      'with a default' => 'def x(n, step = 1) = n.times.sum { |i| i * step }',
      'with a default that only Ruby knows' => 'def x(n, step = rand(5)) = n.times.sum { |i| i * step }',
      'by keyword' => 'def x(n, step:, more: 2) = n.times.sum { |i| i * step * more }',
      'that can be nil' => "def x(n, max = nil)\n  max ||= 5\n  n.times.sum { |i| i * max }\nend",
      'that is only a yes or a no' => 'def x(n, on: false) = n.times.sum { |i| on ? i : 1 }',
      'in a private def' => 'private def x(n) = n.times.sum { |i| i }',
    }.each do |what, code|
      it(what) { expect(in_c(code)).to eq(['Object#x']) }
    end

    it 'that one method in C gives to another' do
      code = <<~RUBY
        def low(n) = n.times.sum { |i| part(i) + part(i, 2) + part(i, by: 3) }
        def part(i, add = i, by: 1) = (i + add) * by
      RUBY

      expect(in_c(code)).to eq(['Object#low'])
    end
  end

  describe 'strings and tables' do
    {
      'reads bytes' => 'def x(text) = text.each_byte.sum { |byte| byte }',
      'changes a string with setbyte' => 'def x(text) = text.bytesize.times { |i| text.setbyte(i, 0) }',
      'makes a string' => "def x(n)\n  out = ''.b\n  n.times { |i| out << (i & 127) }\n  out\nend",
      'makes a list' => "def x(n)\n  out = []\n  n.times { |i| out << i }\n  out\nend",
      'reads a table' => "ALPHABET = 'abc'\ndef x(n) = n.times.sum { |i| ALPHABET.getbyte(i % 3) }",
      'reads a constant that it only knows when it runs' => "X = B::X\ndef x(n) = n.times.sum { |i| i + X }",
      'reads a list of lists' => 'def x(a, k) = a.sum { |row| row[k] }',
      'reads an item of an item' => 'def x(a, n) = n.times.sum { |i| a[i][0] * a.first.size }',
      'makes a list of lists' => 'def x(n) = Array.new(n) { |i| Array.new(n) { |j| i * j * 0.5 } }',
      'fills lists that start empty' => "def x(n)\n  a = Array.new(3) { [] }\n  n.times { a[it % 3] << 1.5 }\n  a\nend",
      'makes a list of true and false' => "def x(n)\n  a = Array.new(n, true)\n  n.times { a[it] = false }\n  a\nend",
      'reads a table of tables' => "GRID = [[1, 2], [3, 4]].freeze\ndef x(n) = n.times.sum { |i| GRID[i % 2][0] }",
      'takes an argument that it does not use' => 'def x(n, _other) = n.times.sum { |i| i }',
    }.each do |what, code|
      it(what) { expect(in_c(code)).to eq(['Object#x']) }
    end

    it 'gives a row to another method' do
      code = "def row(list) = list.sum { |i| i * 2 }\ndef x(a) = a.size.times.sum { |i| row(a[i]) }"

      expect(in_c(code)).to eq(['Object#row', 'Object#x'])
    end

    {
      'def x(list) = list.each { |i| list << i }' => 'changes a list that is not its own',
      "def x(text)\n  text.bytesize\n  text << 1\nend" => 'changes a String that is not its own',
      'def secure_equal(a, b) = a.bytes.sum { |i| i ^ b }' => 'compares a secret',
    }.each do |code, why|
      it("leaves in Ruby: #{why}") { expect(reason(code)).to eq(why) }
    end
  end

  describe 'constants' do
    it 'takes the one that Ruby finds from that place, and not another with the same name' do
      code = <<~RUBY
        module A
          LIMIT = 1

          def self.near(n) = (1..n).sum { |i| i + LIMIT }
          def self.far(n) = (1..n).sum { |i| i + Zlib::LIMIT }
        end
      RUBY

      expect(in_c(code)).to eq(['A.near'])
    end
  end

  describe 'what stays in Ruby' do
    it 'a small method, where the jump into C costs more than the work' do
      code = 'def add(a, b) = a + b'

      expect([in_c(code), unit(code).compiled.size]).to eq([[], 1])
      expect(in_c('def last(page, total) = [page * 25, total].min')).to eq([])
    end

    {
      'def x(n) = puts(n)' => 'calls `puts`, which stays in Ruby',
      'def x(n, **more) = n + more[:a]' => '`*list`, `**options`, `&block` or `(a, b)`',
      'def x(*list) = list.sum { |i| i }' => '`*list`, `**options`, `&block` or `(a, b)`',
      'def x((a, b)) = a + b' => '`*list`, `**options`, `&block` or `(a, b)`',
      'def x(a, b = 1, c) = a + b + c' => '`*list`, `**options`, `&block` or `(a, b)`',
      'def x(_, _) = _ + 1' => 'an argument with the name of another one, or of a word of Ruby',
      'def x(n, if: 1) = n + 1' => 'an argument with the name of another one, or of a word of Ruby',
      'def x(n) = n.times { |i| yield i }' => 'uses yield',
      "def x(#{('a'..'n').to_a.join(', ')}) = a" => 'more than 13 arguments',
      'def x(n) = @total = n' => 'changes an @variable',
      "def x(n) = 'text'" => 'uses a text',
      "def x(n)\n  total = 0\n  n.times { total += 1.5 }\n  total\nend" => '`total` is int and then float',
      "def x(n)\n  y = 1 if n > 2\n  y + 1\nend" => '`y` can be nil',
      'def x(n) = n + LIMIT' => 'constant `LIMIT` is not in the files, or has two values',
      "LIMIT = 1\nLIMIT = 2\ndef x(n) = n + LIMIT" => 'constant `LIMIT` is not in the files, or has two values',
      'def x(n) = 2**64 + 18_446_744_073_709_551_616' => 'a very large integer',
    }.each do |code, why|
      it "says why: #{why} (#{code.lines.last.strip})" do
        expect(reason(code)).to eq(why)
      end
    end

    it 'a method with `# rb2c: ruby`, and the ones that call it' do
      code = <<~RUBY
        # Its time says nothing about the token.
        # rb2c: ruby
        # @return [Boolean]
        def same(a, b) = a.bytesize.times.sum { |i| a.getbyte(i) ^ b.getbyte(i) }

        def call(a, b) = same(a, b)
        def other(n) = n.times.sum { |i| i }
      RUBY

      expect(in_c(code)).to eq(['Object#other'])
    end

    # The parent can be in a gem, with a method of the same name.
    it 'a call that can go to a parent or a module, and not to the method outside of the class' do
      body = " def total(n) = (1..n).sum { |i| weight(i) }\nend\ndef weight(i) = i\n"
      starts = ['class A < Base', "class A\n include Base", "class A\n extend Base"]

      expect(starts.map { in_c("#{it}\n#{body}") }).to all(eq([]))
      expect(in_c("class A\n#{body}")).to eq(['A#total'])
    end

    it 'a call to a method that a subclass can change' do
      code = <<~RUBY
        class A
          def side(i) = i
          def area(n) = (1..n).sum { |i| side(i) }
        end

        class B < A
          def side(i) = i * 2
        end
      RUBY

      expect(in_c(code)).to eq([])
    end
  end

  describe '#ruby_code' do
    it 'adds the hook on the same lines, so the lines of the errors stay right' do
      code = "def total(n)\n  (1..n).sum { |i| i }\nend\n\nputs 1\n"
      one = unit(code)

      expect(one.ruby_code(one.program.files.keys.first)).to eq("RB2C.hook(self, 0, #{code.sub("end\n", "end)\n")}")
    end

    it 'asks the C inside of the method when Ruby has to read the arguments' do
      code = "def total(n, by: 1)\n  n.times.sum { |i| i * by }\nend\n"
      one = unit(code)
      lines = one.ruby_code(one.program.files.keys.first).lines

      expect(lines.size).to eq(3)
      expect(lines.first).to start_with('RB2C.keep(def total(n, by: 1); __rb2c = ::RB2C.try_0(self, n, by);')
    end

    it 'counts bytes, not letters' do
      code = "NAME = 'ação'\ndef total(n) = n.times { |i| i }\n"
      one = unit(code)
      found = one.ruby_code(one.program.files.keys.first)

      expect(found).to end_with("RB2C.hook(self, 0, def total(n) = n.times { |i| i })\n".b)
    end
  end

  it 'says where the code is wrong' do
    expect { unit('def x(') }.to raise_error(RB2C::Error, /code\.rb/)
  end
end

# frozen_string_literal: true

require_relative 'values'
require_relative 'ways'

module Fuzz
  # Writes a random program: many small methods, and calls with good and bad arguments. The same seed gives the same
  # text.
  class Maker
    include Values
    include Ways

    # The word of each part of grammar.txt, and its lines
    GRAMMAR = File.read("#{__dir__}/grammar.txt").split("\n\n").drop(1).to_h do |part|
      name, *lines = part.lines(chomp: true)

      [name.to_sym, lines.map(&:strip)]
    end.freeze

    # Numbers that code can have. The larger ones are only in the arguments.
    WRITTEN = {
      int: ['0', '1', '2', '3', '5', '-1', '10', '31', '255', '65_521', '9_007_199_254_740_993',
            '4_611_686_018_427_387_903',],
      float: ['0.0', '1.0', '0.5', '-1.5', '2.0', '0.1', '100.0', '9_007_199_254_740_992.0', 'Math::PI'],
      bool: ['({atom} < {atom})', '({atom} > {digit})', '(@q < {real})'],
      ints: ['TABLE', '[1, 2, 3]'], floats: ['CURVE', '[0.5, 1.5]'], str: ["'abc'", "''.b"],
      grid: ['GRID', '[[1, 2], [3]]'], chart: ['CHART', '[[0.5], [1.5, 2.5]]'],
    }.freeze

    HELPERS = /helper|curve|deep|optional|named/
    KINDS = [:int, :int, :float, :ints, :floats, :str, :grid, :chart].freeze

    NEW = { 'i' => :int, 'f' => :float, 'l' => :ints, 'd' => :floats, 'w' => :int }.freeze

    attr_reader :methods

    def initialize(seed, count)
      @random = Random.new(seed)
      @methods = {}
      @calls = []

      count.times { add("f#{it}") }
    end

    def program(head) = "#{head}\nclass Box\n#{helpers}\n#{@methods.values.join("\n")}\nend\n\n#{@calls.join("\n")}\n"

    private

    def add(name)
      kinds = Array.new(@random.rand(1..3)) { pick(KINDS) }
      choose(kinds)
      @methods[name] = method(name, kinds)

      100.times do
        state = "#{value(:int)}, #{value(:float)}"
        @calls << "call(#{name.to_sym.inspect}, [#{state}], [#{values(kinds, false)}], {#{values(kinds, true)}})"
      end
    end

    # They do not call each other, or that would never end.
    def helpers
      @alone = true
      start([:int, :int])
      list = ['1', '2'].map { "def helper#{it}(a0, a1) = #{write(:int, 2)}" }

      start([:float, :float])
      "#{list.join("\n")}\ndef curve(a0, a1) = #{write(:float, 2)}\n" \
        "def optional(n, more = n + 1, on = false) = on ? n - more : n + (more & 255)\n" \
        "def named(n, by: 2, limit: nil)\n  limit ||= 100\n  [n, limit].min - by\nend\n" \
        "def deep(n, x) = n <= 0 ? x : deep(n - 1, x * 3 + n)\n" \
        "TABLE = [3, 1, 4, 1, 5, 9, 2, 6].freeze\nCURVE = [0.5, -1.25, 3.0].freeze\n" \
        "GRID = [[1, 2, 3], [4, 5, 6]].freeze\nCHART = [[0.5, 1.5].freeze, [2.5]].freeze\n" \
        'def initialize(p, q) = (@p = p; @q = q)'
    end

    def start(kinds)
      @count = 0
      @given = kinds.each_with_index.map { |kind, place| ["a#{place}", kind] }
      @mine = []
      @seen = [*@given]
      @loops = 0
    end

    def method(name, kinds)
      @alone = false
      start(kinds)
      @seen.push(['@p', :int], ['@q', :float])

      lines = [*first_lines(name), *locals]
      @random.rand(0..2).times { lines << statement(2) }
      lines << fill(pick(GRAMMAR[:loop]), 2)
      @random.rand(0..1).times { lines << statement(2) }

      [*lines, last, 'end', ''].join("\n")
    end

    # Most methods give all their numbers, so a mistake in one of them can be seen.
    def last
      kind = pick([:int, :int, :float, :any])
      return any(2) if kind == :any

      "[#{[*names(@mine, kind), write(kind, 2), write(kind, 2)].join(', ')}]"
    end

    def locals
      chosen = self.class::LOCALS.to_a.sample(@random.rand(0..3), random: @random)

      [[:int, nil], [:float, nil], *chosen].map do |kind, empty|
        line = "#{name = fresh} = #{empty || write(kind, 1)}"
        @mine << [name, kind]
        @seen << [name, kind]

        line
      end
    end

    def fresh = "v#{@count += 1}"

    def pick(list) = list.sample(random: @random)

    def any(depth) = write(pick([:int, :int, :float, :bool, :ints, :floats, :str, :grid, :chart]), depth)

    # Some code that gives this kind of value.
    def write(kind, depth)
      return atom(kind) if depth <= 0 || @random.rand < 0.1

      fill(pick(GRAMMAR[kind].reject { @alone && it.match?(HELPERS) }), depth - 1)
    end

    def atom(kind)
      names = @seen.filter_map { |name, one| name if one == kind }

      names.empty? || @random.rand < 0.2 ? fill(pick(WRITTEN[kind]), 0) : pick(names)
    end

    # The variables that a template makes are only for the rest of it.
    def fill(template, depth)
      before = @seen.dup
      made = nil

      template.gsub(/\{(\w+)\}|\$([a-z])|\$_/) do
        word, letter = Regexp.last_match.captures
        next hole(word.to_sym, depth) if word
        next made unless letter

        @seen += [[made = fresh, NEW[letter]]]
        made
      end
    ensure
      @seen = before
    end

    def hole(word, depth)
      return write(word, depth) if WRITTEN.key?(word)
      return fill(pick(GRAMMAR[word]), depth - 1) if GRAMMAR.key?(word)

      word == :any ? any(depth) : send("some_#{word}", depth)
    end

    def statement(depth)
      list = GRAMMAR[:statement]
      list += GRAMMAR[:loop] if depth.positive? && @loops < 2

      fill(pick(list), depth)
    end

    def some_digit(_) = @random.rand(10).to_s

    def some_atom(_) = atom(:int)

    def some_real(_) = atom(:float)

    def some_body(depth) = Array.new(@random.rand(1..2)) { statement(depth - 1) }.join("\n")

    # What a loop does in each turn.
    def some_turn(depth)
      @loops += 1

      [*(fill(pick(GRAMMAR[:jump]), 1) if @random.rand < 0.3), some_body(depth)].join("\n")
    ensure
      @loops -= 1
    end

    def some_given(_) = pick(['TABLE', '[4, 5, 6]', *names(@given, :ints)])

    def some_table(_) = pick(['GRID', '[[4, 5], [6]]', *names(@given, :grid)])

    def some_text(_) = pick(["'text'", *names(@given, :str)])

    def names(list, kind) = list.filter_map { |name, one| name if one == kind }

    def some_set(depth)
      name, kind = pick(@mine.select { |_, one| [:int, :float].include?(one) })
      return "#{name} #{fill(pick(GRAMMAR[:step]), depth)}" if kind == :int && @loops.positive?

      "#{name} = #{write(kind, depth)}"
    end

    # A list or a string that the method made.
    def some_add(depth)
      name, kind = pick(@mine.reject { |_, one| [:int, :float].include?(one) })
      return some_set(depth) unless name
      return pick(["#{name} << (#{write(:int, depth)} & 255)", "#{name} << #{some_text(0)}"]) if kind == :str

      pick(changes(name, self.class::LISTS[kind], depth))
    end

    def changes(name, item, depth)
      inside = self.class::LISTS[item]
      list = ["#{name} << #{write(item, depth)}", "#{name}[#{some_digit(0)}] = #{write(item, depth)}"]
      list << "#{name}[#{fill('{tiny}', 0)}][0] = #{write(inside, depth)}" if inside

      list
    end

    # A change of a string of the user, which the C has to take back when it gives up.
    def some_poke(depth)
      name = pick(names(@given + @mine, :str)) or return some_set(depth)

      place = fill('{tiny}', depth)

      # The second one gives another answer when Ruby finds a string that the C has changed and not put back
      pick(["#{name}.setbyte(#{place}, #{write(:int, depth)})",
            "#{name}.setbyte(#{place}, #{name}.getbyte(#{place}) + #{write(:int, depth)})",])
    end
  end
end

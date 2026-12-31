# frozen_string_literal: true

module RB2C
  class Compiler
    # Loops, and the methods whose block becomes one.
    module Loops
      FOLDS = [:sum, :count, :any?, :all?, :none?, :reduce, :inject, :map, :collect].freeze
      PLAIN = [:each, :times, :upto, :downto, :loop, :each_with_index, :each_slice, :each_byte].freeze
      LINKS = [:times, :upto, :downto, :each_with_index, :each_slice, :each_byte].freeze

      TURNS = 1024

      Jump = Data.define(:stop, :following, :value, :types)

      private

      def looped?(node) = (FOLDS + PLAIN).include?(node.name) && node.block.is_a?(Prism::BlockNode)

      # A loop in C. It stops after TURNS turns, looks for signals, and goes on. So the loop inside has no call to Ruby,
      # and gcc can keep in registers what does not change.
      def turns(test, step, &)
        left = fresh('left')
        @declared << "int64_t #{left};"
        emit "#{left} = #{TURNS};"

        blocks(test, [*test, "#{left} > 0"].join(' && '), [*step, "#{left}--"].join(', '),
               ["#{TURNS} - #{left}", "#{left} = #{TURNS}"], &)
      end

      # The same from `index` up to `to`, where the index counts too. A list can get shorter when other Ruby code runs,
      # so only a number that stays is asked once in each block.
      def climb(index, to, test = "#{index} < #{to}", last = to, &)
        from, stop = Array.new(2) { fresh('p') }
        @declared << "int64_t #{from}, #{stop};"
        emit "#{from} = #{index};"

        first = "#{stop} = #{index} < #{last} - #{TURNS} ? #{index} + #{TURNS} : #{last};"
        inside = [*(test unless to.match?(/\At\d+\z/)), "#{index} < #{stop}"].join(' && ')

        blocks(test, inside, "#{index}++", ["#{index} - #{from}", "#{from} = #{index}"], first, &)
      end

      # `spent` is the C that says how many turns there were, and the C that starts to count again.
      def blocks(test, inside, step, spent, first = nil)
        @loops = true
        ticks

        emit "for (; #{test}; ) {"
        emit first if first
        emit "for (; #{inside}; #{step}) {"
        yield
        emit '}'
        poll(spent)
        emit '}'

        spent
      end

      # Lets Ruby run its signals, timeouts and GC of other Ractors. A short loop inside of others counts too.
      def poll((turns, again))
        emit "ticks += #{turns};"
        emit "#{again};"
        emit "if (RB_UNLIKELY(ticks >= #{TURNS})) {"
        emit 'ticks = 0;'
        emit 'rb_thread_check_ints();'
        reload
        emit '}'
      end

      def ticks = @declared.include?('unsigned ticks = 0;') || @declared.unshift('unsigned ticks = 0;')

      def while_loop(node)
        skip 'begin ... end while' if node.begin_modifier?

        without_end do |jump|
          test = condition(node.predicate)
          emit "if (#{'!' if node.is_a?(Prism::WhileNode)}(#{test})) goto #{jump.stop};"
          inside(jump) { statement(node.statements) }
        end

        nil
      end

      def without_end
        jump = Jump.new(fresh('stop'), fresh('next'), nil, [])

        spent = turns(nil, nil) do
          maybe { yield jump }
          emit "#{jump.following}: (void)0;"
        end

        close(jump, spent)
      end

      def close(jump, spent)
        emit "#{jump.stop}: (void)0;"
        poll(spent)
      end

      def inside(jump)
        @jumps << jump

        yield
      ensure
        @jumps.pop
      end

      def jump(node)
        target = @jumps.last or skip 'break or next outside a loop'
        list = node.arguments&.arguments || []

        if node.is_a?(Prism::BreakNode)
          skip 'break with a value' if list.any?
          skip 'break out of a sum' if target.value

          target.types << :break
          emit "goto #{target.stop};"
        else
          next_value(target, list)

          emit "goto #{target.following};"
        end

        [:never, nil]
      end

      def next_value(target, list)
        return unless target.value

        skip 'next without a value' unless list.size == 1

        target.value.call(*expr(list.first))
      end

      # A call with a block, as a C loop.
      def each_loop(node, value)
        return forever(node, value) if node.name == :loop && node.receiver.nil?

        skip "calls `#{node.name}`" unless node.receiver
        source = linked(node) || source(node)
        return fold(node, source) if FOLDS.include?(node.name)

        jump = run(node, source) { |body| statement(body) }

        value ? returned(node.name, source, jump) : [:nil, '0']
      end

      # A loop gives what it went through, and nil after a `break`.
      def returned(name, source, jump)
        skip "uses what `#{name}` returns" if jump.types.include?(:break) || !source[:self]

        type, value = source[:self]
        type == :any ? temp(:any, value) : [type, value]
      end

      def for_loop(node, value)
        skip 'uses `for` with more variables' unless node.index.is_a?(Prism::LocalVariableTargetNode)

        source = go_through(node.collection, :each, [])
        type = source[:list] ? Lists::ITEMS[source[:list].first] : :int

        # The variable goes on after the loop, but an empty loop does not give it a value
        find(node.index.name) || declare(node.index.name, type)
        jump = run(node, source) { |body| statement(body) }

        value ? returned('for', source, jump) : [:nil, '0']
      end

      def forever(node, value)
        skip 'uses what `loop` returns' if value

        @scopes << {}
        without_end { |jump| inside(jump) { statement(node.block.body) } }
        @scopes.pop

        [:nil, '0']
      end

      # n.times.map { }, list.each_slice(3).sum { }: the first call says what to go through.
      def linked(node)
        link = node.receiver
        return unless link.is_a?(Prism::CallNode) && LINKS.include?(link.name) && link.receiver && !link.block

        index = link.name == :each_with_index
        known = FOLDS - (index ? [:reduce, :inject] : [])
        skip "`#{node.name}` of `#{link.name}`" unless known.include?(node.name)

        # With one name, the block gets the item and its index in a list
        skip 'a block with other arguments' if index && block_names(node.block).size != 2

        source(link)
      end

      # What the loop goes through: the start, the test, the step, and the values of the block.
      def source(node) = go_through(node.receiver, node.name, node.arguments&.arguments || [])

      def go_through(receiver, name, list)
        receiver = receiver.body.body.first if receiver.is_a?(Prism::ParenthesesNode) && receiver.body.body.size == 1
        return range(receiver) if receiver.is_a?(Prism::RangeNode)

        from = expr(receiver)
        return items(name, list, *from) if list?(from.first)
        return each_byte(name, from) if from.first == :str

        skip "`#{name}` of #{from.first}" unless from.first == :int && PLAIN.include?(name)

        case name
        when :times then { from: 'INT64_C(0)', to: from.last, exclusive: true, self: from }
        when :upto, :downto
          type, to = expr(list.first)
          skip "`#{name}` a float" unless type == :int

          { from: from.last, to:, down: name == :downto, self: from }
        else skip "`#{name}` of an integer"
        end
      end

      def each_byte(name, text)
        skip "calls `#{name}` of a String" unless name == :each_byte

        { from: 'INT64_C(0)', to: "RSTRING_LEN(#{text.last})", exclusive: true, text: text.last, self: text }
      end

      def range(node)
        skip 'a range without an end' unless node.left && node.right

        type, from = expr(node.left)
        other, to = expr(node.right)
        skip 'a range that is not of integers' unless type == :int && [:int, :float].include?(other)

        if other == :float
          skip 'a range that excludes a float' if node.exclude_end?

          _, to = to_int("floor(#{to})")
        end

        source = { from:, to:, exclusive: node.exclude_end? }
        return source if other == :float

        source.merge(self: [:any, "rb_range_new(LL2NUM(#{from}), LL2NUM(#{to}), #{node.exclude_end? ? 1 : 0})"])
      end

      def items(name, args, type, list)
        source = { from: 'INT64_C(0)', to: length(type, list), exclusive: true, list: [type, list],
                   self: [type, list], }
        return source.merge(index: name == :each_with_index) unless name == :each_slice

        kind, size = args.size == 1 ? expr(args.first) : nil
        skip 'each_slice of something else' unless kind == :int

        # A size of 0 is an ArgumentError
        give_up_if "#{size} <= 0"
        _, size = temp(:int, "#{size} > #{length(type, list)} ? #{length(type, list)} + 1 : #{size}")

        source.merge(slice: size)
      end

      def run(node, source, value: nil, extra: nil)
        jump = Jump.new(fresh('stop'), fresh('next'), value, [])
        _, index = temp(:int, source[:from])

        # The end cannot overflow: INT64_MAX is far from any list or range that ends
        give_up_if "#{source[:to]} >= INT64_MAX - #{TURNS} || #{source[:to]} <= INT64_MIN + #{TURNS}"
        @scopes << {}

        spent = walk(source, index) do
          maybe do
            bind(node, source, index, extra)
            inside(jump) { yield node.is_a?(Prism::ForNode) ? node.statements : node.block.body }
          end

          emit "#{jump.following}: (void)0;"
        end

        @scopes.pop
        close(jump, spent)

        jump
      end

      def walk(source, index, &)
        to = source[:to]
        return turns("#{index} >= #{to}", "#{index}--", &) if source[:down]
        return turns("#{index} < #{to}", "#{index} += #{source[:slice]}", &) if source[:slice]
        return climb(index, to, &) if source[:exclusive]

        climb(index, to, "#{index} <= #{to}", "#{to} + 1", &)
      end

      def bind(node, source, index, extra)
        return write(node.index.name, *current(source, index)) if node.is_a?(Prism::ForNode)

        names = block_names(node.block)
        values = if source[:slice] && extra.nil? && names.size > 1
                   pieces(source, index,
                          names.size)
                 else
                   [*extra, current(source, index)]
                 end
        values << temp(:int, index) if source[:index]
        skip 'a block with other arguments' if names.size > values.size

        names.zip(values) do |name, (type, c)|
          variable = declare(name, type)
          variable.origin = @origins[c]
          emit "#{variable.c} = #{c};"
          @assigned |= [variable]
        end
      end

      # list.each_slice(3) { |r, g, b| ... }, where a short slice would give nil.
      def pieces(source, index, count)
        type, list = source[:list]
        give_up_if "#{source[:slice]} < #{count} || #{index} + #{count} > #{length(type, list)}"

        Array.new(count) { |place| item(type, list, "#{index} + #{place}") }
      end

      def current(source, index)
        return temp(:int, "(uint8_t)RSTRING_PTR(#{source[:text]})[#{index}]") if source[:text]
        return temp(:int, index) unless source[:list]
        return item(*source[:list], index) unless source[:slice]

        type, list = source[:list]
        temp(type, part(type, list, index, source[:slice]))
      end

      def block_names(block)
        return [:it] if block.parameters.is_a?(Prism::ItParametersNode)

        list = block.parameters or return []
        skip 'a block with other arguments' unless list.is_a?(Prism::BlockParametersNode) && list.locals.empty?

        params = list.parameters or return []
        simple = params.compact_child_nodes.all?(Prism::RequiredParameterNode)
        skip 'a block with other arguments' unless simple

        params.requireds.map(&:name)
      end

      def fold(node, source)
        list = node.arguments&.arguments || []

        case node.name
        when :sum then list.empty? ? sum(node, source) : skip('sum with a start')
        when :count then count(node, source)
        when :map, :collect then map(node, source)
        when :reduce, :inject then list.size == 1 ? reduce(node, source, list.first) : skip('reduce without a start')
        else search(node, source)
        end
      end

      def count(node, source)
        _, total = temp(:int, '0')
        sink = ->(type, value) { emit "if (#{truth(type, value)}) #{total}++;" }
        run(node, source, value: sink) { |body| finish(body(body), sink) }

        [:int, total]
      end

      def finish(result, sink) = result.first == :never || sink.call(*result)

      def search(node, source)
        hit = node.name != :all?
        _, found = temp(:bool, node.name == :any? ? 'false' : 'true')

        sink = lambda do |type, value|
          emit "if (#{'!' unless hit}(#{truth(type, value)})) {"
          emit "#{found} = #{node.name == :any?};"
          emit "goto #{@jumps.last.stop};"
          emit '}'
        end

        run(node, source, value: sink) { |body| finish(body(body), sink) }

        [:bool, found]
      end

      def reduce(node, source, start)
        type, first = expr(start)
        _, total = temp(type, first)

        sink = lambda do |given, value|
          skip "reduce is #{type} and then #{given}" unless given == type

          emit "#{total} = #{value};"
        end

        run(node, source, value: sink, extra: [[type, total]]) { |body| finish(body(body), sink) }

        [type, total]
      end

      # Ruby adds floats with a correction (Kahan-Babuska), so this one does too.
      def sum(node, source)
        kind = nil
        total = fresh('t')
        start = @lines.size
        lines = @lines
        _, seen = temp(:bool, 'false')

        sink = lambda do |type, value|
          skip "a sum of #{type}" unless [:int, :float].include?(type)
          skip 'a sum of two types' if kind && kind != type

          kind = type
          emit "#{seen} = true;"

          if type == :int
            give_up_if "__builtin_add_overflow(#{total}, #{value}, &#{total})"
          else
            emit "rb2c_add(&#{total}, #{value});"
          end
        end

        run(node, source, value: sink) { |body| finish(body(body), sink) }
        skip 'a sum of nothing' unless kind

        # It starts again each time that the code arrives here, as in a sum inside a sum
        @declared << "#{kind == :int ? 'int64_t' : 'struct rb2c_sum'} #{total};"
        lines.insert(start, kind == :int ? "#{total} = 0;" : "#{total} = (struct rb2c_sum){0.0, 0.0};")
        return [:int, total] if kind == :int

        # The sum of nothing is the integer 0
        give_up_if "!#{seen}"
        temp(:float, "#{total}.f + #{total}.c")
      end
    end
  end
end

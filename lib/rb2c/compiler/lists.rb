# frozen_string_literal: true

module RB2C
  class Compiler
    # Lists: the ones of the user, which are normal arrays and never change here, and the ones that the C makes, in
    # c/lists.c. A list can have lists inside, one level deep.
    module Lists
      # What each list has inside. `raw` is one that the C made.
      ITEMS = { ints: :int, floats: :float, int_rows: :ints, float_rows: :floats,
                raw_ints: :int, raw_floats: :float, raw_bools: :bool,
                raw_int_rows: :raw_ints, raw_float_rows: :raw_floats, raw_bool_rows: :raw_bools, }.freeze

      RAW = ITEMS.select { |type, _| type.start_with?('raw') }.invert.freeze

      # When a method takes lists of the user and new ones for the same variable, the new ones are arrays too.
      ARRAYS = { int: :ints, float: :floats }.freeze

      LETTERS = { raw_ints: 'i', raw_floats: 'f', raw_bools: 'b' }.freeze
      FIELDS = { int: 'i', bool: 'i', float: 'f' }.freeze

      # Where a list comes from: the `[]` of the code, and the one of its rows. An item knows the `[]` that it was in.
      Origin = Struct.new(:node, :inner, :outer)

      # The C that makes an Array of it.
      def self.box(type)
        return '%s' unless RAW.value?(type)

        row = ITEMS[type]

        LETTERS.key?(row) ? "rb2c_box_rows(%s, '#{LETTERS[row]}')" : "rb2c_box(%s, '#{LETTERS[type]}')"
      end

      private

      def list?(type) = ITEMS.key?(type)
      def raw?(type) = RAW.value?(type)
      def rows?(type) = list?(ITEMS[type])

      # The type of a new list with these items.
      def list_of(item)
        kinds = @raw ? RAW : ARRAYS
        skip "a list of #{item}" unless kinds.key?(item)

        kinds[item]
      end

      def length(type, list) = raw?(type) ? "rb2c_raw(#{list})->size" : "RARRAY_LEN(#{list})"

      def layout(type) = rows?(type) ? '&rb2c_rows' : '&rb2c_numbers'

      # A new and empty list. `room` is how many items it will have, when that is known.
      def empty(type, room = '0') = raw?(type) ? "rb2c_new(#{layout(type)}, #{room})" : 'rb_ary_new()'

      def push(type, list, value)
        return emit("rb_ary_push(#{list}, #{format(BOX[ITEMS[type]], value)});") unless raw?(type)

        emit "rb2c_give(#{list}, (union rb2c_item){.#{FIELDS.fetch(ITEMS[type], 'v')} = #{value}});"
      end

      # Only the arrays need a mark: a raw list is always one that the C made.
      def mine(value) = raw?(value.first) ? value : own!(value)

      def item(type, list, place)
        kind = ITEMS[type]

        if raw?(type)
          value = temp(kind, "rb2c_raw(#{list})->items[#{place}].#{FIELDS.fetch(kind, 'v')}")
          @origins[value.last] = @origins[list]&.inner || Origin.new(nil, nil, @origins[list]&.node)

          return value
        end

        _, value = temp(:any, "RARRAY_AREF(#{list}, #{place})")

        test, open = { int: ['FIXNUM_P', 'FIX2LONG'], float: ['RB_FLOAT_TYPE_P', 'RFLOAT_VALUE'] }[kind]
        give_up_if "!#{test || 'rb2c_row'}(#{value})"

        temp(kind, "#{open}(#{value})")
      end

      # The code says `[]`, and only later what goes in. Then the method starts again, with the type of that.
      def retype(list, type, value = nil, item = nil)
        from = @origins[list]
        inside = @origins[value]

        raise Retype.new(inside.node, item) if inside&.node && item
        raise Retype.new(from.node, type) if from&.node
        raise Retype.new(from.inner.node, ITEMS[type]) if from&.inner&.node && rows?(type)
      end

      # rows[i - 1][k], before the code says that `rows` has lists
      def deeper(value)
        node = @origins[value]&.outer

        raise Retype.new(node, RAW[RAW[:int]]) if node
      end

      # list.map { }
      def map(node, source)
        type = nil
        list = fresh('t')
        lines = @lines
        start = @lines.size
        emit ''

        sink = lambda do |kind, value|
          found = list_of(kind)
          retype(list, found, value, ITEMS[type]) if type && type != found
          skip 'a list of two types' if type && type != found

          type = found
          @origins[list] ||= Origin.new(nil, @origins[value])
          push(type, list, value)
        end

        run(node, source, value: sink) { |body| finish(body(body), sink) }
        skip 'a list of nothing' unless type

        # Only now the type is known
        hold(type, list)
        lines[start] = "#{list} = #{empty(type, source[:exclusive] ? source[:to] : '0')};"

        mine([type, list])
      end

      def array?(node) = node.is_a?(Prism::ConstantReadNode) && node.name == :Array

      # Array.new(size, number) and Array.new(size) { |i| number }
      def new_list(node, list)
        size = list.first && expr(list.first)
        skip 'Array.new without a size' unless size&.first == :int

        # Ruby has an ArgumentError for these
        give_up_if "#{size.last} < 0 || #{size.last} > (INT64_C(1) << 40)"

        source = { from: 'INT64_C(0)', to: size.last, exclusive: true }
        return map(node, source) if node.block.is_a?(Prism::BlockNode) && list.size == 1

        skip 'Array.new with other arguments' if node.block || list.size != 2

        filled(size.last, *expr(list.last))
      end

      def filled(size, kind, value)
        type = list_of(kind)
        out = temp(type, empty(type, size))
        _, index = temp(:int, 'INT64_C(0)')
        @origins[out.last] = Origin.new(nil, @origins[value])

        climb(index, size) { push(type, out.last, value) }

        mine(out)
      end

      # [], [1, 2, 3] and [[1, 2], [3, 4]]
      def list_node(node)
        return none(node) if node.elements.empty?

        values = node.elements.map { |element| expr(element) }
        types = values.map(&:first).uniq
        same(values) if types.size == 2
        skip 'a list of other things' unless types.size == 1

        type = list_of(types.first)
        return own!(temp(type, "rb_ary_new_from_args(#{values.size}, #{boxed(values)})")) unless raw?(type)

        list = temp(type, empty(type, values.size))
        @origins[list.last] = Origin.new(nil, values.filter_map { @origins[it.last] }.first)
        values.map(&:last).each { push(type, list.last, it) }

        list
      end

      def boxed(values) = values.map { |type, value| format(BOX[type], value) }.join(', ')

      def none(node)
        type = @empties[node] || list_of(:int)
        list = mine(temp(type, empty(type)))
        @origins[list.last] = Origin.new(node)

        list
      end

      # [[], [1.5]]
      def same(values)
        known = values.find { list?(it.first) && @origins[it.last]&.node.nil? } or return

        values.each { |type, value| retype(value, known.first) if type != known.first }
      end

      def changes?(name, receiver) = list?(receiver.first) && [:<<, :push, :append, :[]=].include?(name)

      # Only a list that the C made: nobody else can see it before the `return`.
      def change(name, list, args)
        type, target = list
        skip 'changes a list that is not its own' unless raw?(type) || owned?(target)
        skip "`#{name}` with other arguments" unless args.size == (name == :[]= ? 2 : 1)

        fits(type, target, *args.last)
        return put(type, target, *args) if name == :[]=

        push(type, target, args.last.last)
        list
      end

      def fits(type, target, kind, value)
        if kind != ITEMS[type]
          retype(target, list_of(kind), value, (ITEMS[type] if rows?(type)))
          skip 'a list of two types'
        end

        from = @origins[target]
        from.inner ||= @origins[value] if from
      end

      def put(type, list, place, value)
        skip 'a list with an index that is not an integer' unless place.first == :int

        give_up_if "#{place.last} < 0 || #{place.last} >= #{length(type, list)}"

        if raw?(type)
          emit "rb2c_raw(#{list})->items[#{place.last}].#{FIELDS.fetch(ITEMS[type], 'v')} = #{value.last};"
        else
          emit "rb_ary_store(#{list}, #{place.last}, #{format(BOX[value.first], value.last)});"
        end

        value
      end

      # list[i] += 1
      def update(node)
        list = expr(node.receiver)
        place, *more = node.arguments&.arguments&.map { |arg| expr(arg) }
        skip 'changes something with an index' unless list?(list.first) && place && more.empty?

        value = binary(node.binary_operator, at(list, place), expr(node.value))
        change(:[]=, list, [place, value])
      end

      def list_call(name, type, list)
        case name
        when :dup then copy(type, list)
        when :size, :length then temp(:int, length(type, list))
        when :empty? then temp(:bool, "#{length(type, list)} == 0")
        when :first, :last
          # nil when it is empty
          give_up_if "#{length(type, list)} == 0"

          item(type, list, name == :first ? '0' : "#{length(type, list)} - 1")
        when :max, :min then edge(name, type, list)
        when :sum then total(type, list)
        else skip "calls `#{name}` of a list"
        end
      end

      def copy(type, list)
        if raw?(type)
          value = temp(type, part(type, list, '0', length(type, list)))
          @origins[value.last] = Origin.new(nil, @origins[list]&.inner)

          return value
        end

        skip 'a copy of a list of lists' if rows?(type)
        return own!(temp(type, "rb_ary_dup(#{list})")) unless @raw

        ask(RAW[ITEMS[type]], 'rb2c_open', list, type == :ints)
      end

      def part(type, list, from, count)
        return "rb_ary_subseq(#{list}, #{from}, #{count})" unless raw?(type)

        "rb2c_part(#{layout(type)}, #{list}, #{from}, #{count})"
      end

      # What `pack` gets has to be an Array.
      def array(type, list) = raw?(type) ? temp(:ints, format(BOX[type], list)).last : list

      def edge(name, type, list)
        skip "`#{name}` of other things" unless [:int, :float].include?(ITEMS[type])
        kind, best = list_call(:first, type, list)
        give_up_if "isnan(#{best})" if kind == :float

        through(type, list) do |value|
          give_up_if "isnan(#{value})" if kind == :float
          emit "if (#{value} #{name == :max ? '>' : '<'} #{best}) #{best} = #{value};"
        end

        [kind, best]
      end

      # [a, b].max, where Ruby does not make a list either.
      def edge_of(name, elements)
        values = elements.map { |element| expr(element) }
        kind = values.first.first
        skip "`#{name}` of other things" unless [[:int], [:float]].include?(values.map(&:first).uniq)

        values.map(&:last).each { give_up_if "isnan(#{it})" } if kind == :float
        sign = name == :max ? '>' : '<'

        values.reduce { |best, one| temp(kind, "#{one.last} #{sign} #{best.last} ? #{one.last} : #{best.last}") }
      end

      def total(type, list)
        kind = ITEMS[type]
        skip "a sum of #{kind}" unless [:int, :float].include?(kind)

        # The sum of nothing is the integer 0
        give_up_if "#{length(type, list)} == 0"
        out = fresh('t')

        if kind == :int
          @declared << "int64_t #{out};"
          emit "#{out} = 0;"
          through(type, list) { |value| give_up_if "__builtin_add_overflow(#{out}, #{value}, &#{out})" }

          return [:int, out]
        end

        @declared << "struct rb2c_sum #{out};"
        emit "#{out} = (struct rb2c_sum){0.0, 0.0};"
        through(type, list) { |value| emit "rb2c_add(&#{out}, #{value});" }

        temp(:float, "#{out}.f + #{out}.c")
      end

      def through(type, list)
        _, index = temp(:int, 'INT64_C(0)')

        climb(index, length(type, list)) { yield item(type, list, index).last }
      end
    end
  end
end

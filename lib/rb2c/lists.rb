# frozen_string_literal: true

module RB2C
  # Lists that the C makes, and what it asks of a whole list. They are normal Ruby arrays, so the GC takes care of them.
  module Lists
    KINDS = { int: :ints, float: :floats }.freeze

    private

    # list.map { }
    def map(node, source)
      kind = nil
      list = fresh('t')
      @declared << "VALUE #{list} = Qnil;"
      emit "#{list} = rb_ary_new();"

      sink = lambda do |type, value|
        skip "a list of #{type}" unless KINDS.key?(type)
        skip 'a list of two types' if kind && kind != type

        kind = type
        emit "rb_ary_push(#{list}, #{format(Compiler::BOX[type], value)});"
      end

      run(node, source, value: sink) { |body| finish(body(body), sink) }
      skip 'a list of nothing' unless kind

      own!([KINDS[kind], list])
    end

    def array?(node) = node.is_a?(Prism::ConstantReadNode) && node.name == :Array

    # Array.new(size, number) and Array.new(size) { |i| number }
    def new_list(node, list)
      size = list.first && expr(list.first)
      skip 'Array.new without a size' unless size&.first == :int

      # A negative size is an ArgumentError
      give_up_if "#{size.last} < 0"

      source = { from: 'INT64_C(0)', to: size.last, exclusive: true }
      ticks
      return map(node, source) if node.block.is_a?(Prism::BlockNode) && list.size == 1

      skip 'Array.new with other arguments' if node.block || list.size != 2

      type, value = expr(list.last)
      skip "a list of #{type}" unless KINDS.key?(type)

      _, item = temp(:any, format(Compiler::BOX[type], value))
      _, out = temp(:any, 'rb_ary_new()')
      _, index = temp(:int, 'INT64_C(0)')

      emit "for (; #{index} < #{size.last}; #{index}++) {"
      emit "rb_ary_push(#{out}, #{item});"
      poll
      emit '}'

      own!([KINDS[type], out])
    end

    # [] and [1, 2, 3]
    def list_node(node)
      return own!(temp(@empty, 'rb_ary_new()')) if node.elements.empty?

      values = node.elements.map { |element| expr(element) }
      types = values.map(&:first).uniq
      skip 'a list of other things' unless types.size == 1 && KINDS.key?(types.first)

      items = values.map { |type, value| format(Compiler::BOX[type], value) }
      own!(temp(KINDS[types.first], "rb_ary_new_from_args(#{items.size}, #{items.join(', ')})"))
    end

    def changes?(name, receiver) = Compiler::LISTS.key?(receiver.first) && [:<<, :push, :append, :[]=].include?(name)

    # Only a list that the C made: nobody else can see it before the `return`.
    def change(name, list, args)
      skip 'changes a list that is not its own' unless owned?(list.last)

      kind, value = args.last
      skip "a list of #{kind}" unless KINDS.key?(kind) && args.size == (name == :[]= ? 2 : 1)
      raise Compiler::Retype if KINDS[kind] != list.first

      item = format(Compiler::BOX[kind], value)
      return put(list, args.first, args.last, item) if name == :[]=

      emit "rb_ary_push(#{list.last}, #{item});"
      list
    end

    def put(list, place, value, item)
      skip 'a list with an index that is not an integer' unless place.first == :int

      give_up_if "#{place.last} < 0 || #{place.last} >= RARRAY_LEN(#{list.last})"
      emit "rb_ary_store(#{list.last}, #{place.last}, #{item});"

      value
    end

    # list[i] += 1
    def update(node)
      list = expr(node.receiver)
      place, *more = node.arguments&.arguments&.map { |arg| expr(arg) }
      skip 'changes something with an index' unless Compiler::LISTS.key?(list.first) && place && more.empty?

      value = binary(node.binary_operator, at(list, place), expr(node.value))
      change(:[]=, list, [place, value])
    end

    def list_call(name, type, list)
      case name
      when :dup then own!(temp(type, "rb_ary_dup(#{list})"))
      when :size, :length then temp(:int, "RARRAY_LEN(#{list})")
      when :empty? then temp(:bool, "RARRAY_LEN(#{list}) == 0")
      when :first, :last
        # nil when it is empty
        give_up_if "RARRAY_LEN(#{list}) == 0"

        item(type, list, name == :first ? '0' : "RARRAY_LEN(#{list}) - 1")
      when :max, :min then edge(name, type, list)
      when :sum then total(type, list)
      else skip "calls `#{name}` of a list"
      end
    end

    def edge(name, type, list)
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
      # The sum of nothing is the integer 0
      give_up_if "RARRAY_LEN(#{list}) == 0"
      out = fresh('t')

      if type == :ints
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
      ticks
      _, index = temp(:int, 'INT64_C(0)')

      emit "for (; #{index} < RARRAY_LEN(#{list}); #{index}++) {"
      yield item(type, list, index).last
      poll
      emit '}'
    end
  end
end

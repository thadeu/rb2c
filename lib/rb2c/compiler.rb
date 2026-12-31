# frozen_string_literal: true

require 'rb2c/compiler/branches'
require 'rb2c/compiler/lists'
require 'rb2c/compiler/loops'
require 'rb2c/compiler/numbers'
require 'rb2c/compiler/program'
require 'rb2c/compiler/strings'
require 'rb2c/compiler/words'

module RB2C
  # The C of one method for one list of argument types.
  Variant = Data.define(:method, :types, :name, :ret, :code, :calls, :loops)

  # Compiles a method for given types of its arguments. The types of the rest come from them.
  # The C only reads: when something is not as expected it returns false, and Ruby runs the call from the start.
  class Compiler
    include Numbers
    include Loops
    include Lists
    include Strings
    include Branches

    C = { int: 'int64_t', float: 'double', bool: 'bool', nil: 'char', any: 'VALUE', str: 'VALUE',
          **Lists::ITEMS.transform_values { 'VALUE' }, }.freeze

    BOX = { int: 'LL2NUM(%s)', float: 'DBL2NUM(%s)', bool: '((%s) ? Qtrue : Qfalse)', nil: 'Qnil', any: '%s',
            str: '%s', **Lists::ITEMS.to_h { |type, _| [type, Lists.box(type)] }, }.freeze

    FLOATS = { 'Math::PI' => Math::PI, 'Math::E' => Math::E, 'Float::INFINITY' => Float::INFINITY,
               'Float::EPSILON' => Float::EPSILON, 'Float::NAN' => Float::NAN, 'Float::MAX' => Float::MAX, }.freeze

    # Where a recursion looks at the stack.
    GUARD = '/* guard */'

    # Two `return` with two types: the method then gives a Ruby object.
    class Conflict < StandardError
    end

    # `[]` was taken as a list of integers, and then it got something else.
    class Retype < StandardError
      attr_reader :node, :type

      def initialize(node, type)
        @node = node
        @type = type
        super('needs another type')
      end
    end

    # What can go from one method in C to another. An argument that the call does not give is :missing, and then the
    # other method makes the default.
    PASSED = [:int, :float, :str, :nil, :any, :missing, *Lists::ITEMS.keys].freeze

    # What can be in a default, besides operators.
    PLAIN = [Prism::IntegerNode, Prism::FloatNode, Prism::TrueNode, Prism::FalseNode, Prism::NilNode, Prism::StringNode,
             Prism::ArrayNode, Prism::ParenthesesNode, Prism::StatementsNode, Prism::LocalVariableReadNode,
             Prism::ArgumentsNode,].freeze

    Variable = Struct.new(:c, :type, :owned, :origin)

    def self.name(method, types) = "m#{method.id}_#{types.join('_')}"

    # `known` gives the variant of another method, and compiles it if needed. With `raw`, the lists that the method
    # makes are the ones of c/lists.c, and not arrays.
    def initialize(program, method, types, known, raw: true)
      @program = program
      @method = method
      @types = types
      @known = known
      @raw = raw
      @empties = {}.compare_by_identity
    end

    def call(&progress)
      @progress = progress
      tried = []
      ret = nil

      begin
        build(ret)
      rescue Conflict
        ret = :any
        retry
      rescue Retype => e
        one = [e.node.node_id, e.type]
        skip 'a list of two types' if tried.include?(one)

        tried << one
        @empties[e.node] = e.type
        retry
      end
    end

    private

    def build(ret)
      @ret = ret
      @lines = []
      @declared = []
      @scopes = [{}]
      @assigned = []
      @jumps = []
      @count = 0
      @depth = 0
      @calls = []
      @loops = false
      @owned = []
      @literals = []
      @origins = {}
      @held = []
      @reads = @method.scope
      @writes = @method.calls.any? { it.name == :setbyte }
      @declared << 'VALUE ready = 0;' if @writes

      args = arguments
      outside
      defaults
      type, value = body(@method.node.body)
      give(type, value) unless type == :never

      name = Compiler.name(@method, @types)
      code = code(args)

      Variant.new(method: @method, types: @types, name:, ret: @ret || :nil, code:, calls: @calls.uniq, loops: @loops)
    end

    def arguments
      @method.params.zip(@types).filter_map do |name, type|
        next if type == :missing

        variable = Variable.new(fresh('a'), type)
        @held << variable.c if raw?(type)
        @scopes.last[name] = variable
        @assigned << variable

        "#{C[type]} #{variable.c}"
      end
    end

    # In the order of the `def`, because one can read the ones before it.
    def defaults
      @method.params.zip(@types).each do |name, type|
        next unless type == :missing

        node = @method.arguments.defaults[name]
        skip "the default of `#{name}`" unless plain?(node)

        type, value = expr(node)
        skip "the default of `#{name}`" if type == :never || @literals.include?(value)

        variable = Variable.new(fresh('d'), type, owned?(value), @origins[value])
        hold(type, variable.c)
        emit "#{variable.c} = #{value};"
        @scopes.last[name] = variable
        @assigned << variable
      end
    end

    def plain?(node)
      case node
      when *PLAIN then node.compact_child_nodes.all? { plain?(it) }
      when Prism::ConstantReadNode, Prism::ConstantPathNode
        FLOATS.key?(node.slice) || @program.constants.number?(node, @method.scope)
      when Prism::CallNode
        node.receiver && node.block.nil? && node.compact_child_nodes.all? { plain?(it) }
      else false
      end
    end

    # Instance variables and constants. They are read at the start.
    def outside
      @outside = @program.outside(@method).zip(@types.drop(@method.params.size)).to_h do |name, type|
        variable = Variable.new(fresh('i'), type)
        @declared << "#{C[type]} #{variable.c};"

        [name, variable]
      end

      load_outside(@outside)
    end

    def load_outside(list)
      list.each do |name, variable|
        give_up_if "!rb2c_load_#{variable.type}(#{@program.source(name)}, &#{variable.c})"
      end
    end

    # When other Ruby code could run, it can have given another value to an instance variable.
    def reload
      load_outside(@outside.select { |name, _| name.start_with?('@') })
      forget_ready
    end

    def code(args)
      list = ['struct rb2c_run *run', 'VALUE self', *args, "#{C[@ret || :nil]} *ret"]
      head = "static bool #{Compiler.name(@method, @types)}(#{list.join(', ')})"

      <<~TEXT
        /* #{@method.title} (#{@types.join(', ')}) -> #{@ret || :nil} */
        #{head}
        {
          #{GUARD}
        #{[*@declared, *@lines].map { |line| "  #{line}" }.join("\n")}
        yes:
          #{held}
          return true;
        no:
          #{held}
          return false;
        }
      TEXT
    end

    # The GC must not take a list while the C uses its items.
    def held = @held.map { "RB2C_HOLD(#{it});" }.join(' ')

    # A C variable that has a value from the start.
    def hold(type, name)
      @held << name if raw?(type)

      @declared << "#{C[type]} #{name} = 0;"
    end

    def skip(why) = raise(Skip, why)
    def emit(line) = @lines << line
    def fresh(prefix) = "#{prefix}#{@count += 1}"
    def give_up_if(test) = emit("if (RB_UNLIKELY(#{test})) goto no;")

    # A new C variable with this value.
    def temp(type, value)
      name = fresh('t')
      raw?(type) ? hold(type, name) : @declared << "#{C[type]} #{name};"
      emit "#{name} = #{value};"

      [type, name]
    end

    def give(type, value)
      skip 'uses a text' if @literals.include?(value)
      clash(type, value) if @ret && @ret != :any && @ret != type

      skip 'returns an object' unless BOX.key?(type)
      @given ||= @origins[value] if @ret.nil?
      @ret ||= type
      @progress.call(@ret)

      emit "*ret = #{@ret == :any ? format(BOX[type], value) : value};" unless @ret == :nil
      emit 'goto yes;'
    end

    # `return []` says nothing of what the list has, so it takes the type of the other `return`.
    def clash(type, value)
      if raw?(type) && raw?(@ret)
        retype(value, @ret)
        raise Retype.new(@given.node, type) if @given&.node
      end

      # The caller can use an Array of the user and a new one in the same way
      skip 'returns two kinds of lists' if list?(type) && list?(@ret) && raw?(type) != raw?(@ret)

      raise Conflict
    end

    def capture
      before = @lines
      @lines = []
      @depth += 1
      result = yield

      [@lines, result]
    ensure
      @lines = before
      @depth -= 1
    end

    # What is assigned inside may not run, so it does not count after it.
    def maybe
      before = @assigned.dup
      @depth += 1

      yield
    ensure
      @assigned = before
      @depth -= 1
    end

    # This line runs once, in each call: it is not in an `if` that the C has to ask, or in a loop.
    def always? = @depth.zero? && @jumps.empty? && @scopes.size == 1

    def body(node)
      return [:nil, '0'] unless node
      return sequence(node.body) { |last| expr(last) } if node.is_a?(Prism::StatementsNode)

      expr(node)
    end

    def sequence(nodes)
      nodes[0..-2].each { |node| return [:never, nil] if statement(node) == :never }

      yield nodes.last
    end

    # Runs a node for what it does. Returns :never when nothing runs after it.
    def statement(node)
      :never if Array(run_node(node)).first == :never
    end

    def run_node(node)
      case node
      when nil then nil
      when Prism::StatementsNode then sequence(node.body) { |last| statement(last) }
      when Prism::ParenthesesNode then statement(node.body)
      when Prism::IfNode, Prism::UnlessNode then branch(node)
      when Prism::CaseNode then case_node(node, false)
      when Prism::ForNode then for_loop(node, false) && nil
      when Prism::WhileNode, Prism::UntilNode then while_loop(node)
      when Prism::CallNode then node.block && looped?(node) ? (each_loop(node, false) && nil) : expr(node)
      else expr(node)
      end
    end

    def expr(node)
      case node
      when Prism::IntegerNode then integer(node.value)
      when Prism::FloatNode then [:float, float(node.value)]
      when Prism::TrueNode then [:bool, 'true']
      when Prism::FalseNode then [:bool, 'false']
      when Prism::NilNode then [:nil, '0']
      when Prism::ParenthesesNode then body(node.body)
      when Prism::StatementsNode then body(node)
      when Prism::LocalVariableReadNode then read(node.name)
      when Prism::ItLocalVariableReadNode then read(:it)
      when Prism::InstanceVariableReadNode then temp(@outside[node.name].type, @outside[node.name].c)
      when Prism::StringNode then string_node(node)
      when Prism::ArrayNode then list_node(node)
      when Prism::IndexOperatorWriteNode then update(node)
      when Prism::CaseNode then case_node(node, true)
      when Prism::ForNode then for_loop(node, true)
      when Prism::LocalVariableWriteNode then write(node.name, *expr(node.value))
      when Prism::LocalVariableOperatorWriteNode
        write(node.name, *binary(node.binary_operator, read(node.name), expr(node.value)))
      when Prism::LocalVariableOrWriteNode then or_write(node)
      when Prism::MultiWriteNode then many(node)
      when Prism::IfNode, Prism::UnlessNode then if_value(node)
      when Prism::WhileNode, Prism::UntilNode then while_loop(node) || [:nil, '0']
      when Prism::AndNode, Prism::OrNode then logic(node)
      when Prism::ConstantReadNode, Prism::ConstantPathNode then constant(node)
      when Prism::ReturnNode then leave(node)
      when Prism::BreakNode, Prism::NextNode then jump(node)
      when Prism::CallNode then call_node(node)
      when Prism::ElseNode then body(node.statements)
      else skip Words.reason(node)
      end
    end

    def integer(value)
      skip 'a very large integer' unless value.between?(-(2**63) + 1, (2**63) - 1)

      [:int, "INT64_C(#{value})"]
    end

    def float(value)
      return 'NAN' if value.nan?
      return value.positive? ? 'INFINITY' : '-INFINITY' if value.infinite?

      format('%a', value)
    end

    def find(name)
      @scopes.reverse_each { |scope| return scope[name] if scope.key?(name) }

      nil
    end

    def read(name)
      variable = find(name)
      skip "`#{name}` can be nil" unless variable && @assigned.include?(variable)

      value = temp(variable.type, variable.c)

      @origins[value.last] = variable.origin

      variable.owned ? own!(value) : value
    end

    def write(name, type, value)
      return [:never, nil] if type == :never

      skip "`#{name}` can be nil" unless [:int, :float, :bool, :str].include?(type) || list?(type)
      skip 'uses a text' if @literals.include?(value)

      # What was nil can get a type, when it is for all that comes after
      @scopes.last.delete(name) if find(name)&.type == :nil && always?

      variable = find(name) || declare(name, type, owned: owned?(value))
      skip "`#{name}` is a new object, and then another one" if variable.owned && !owned?(value)
      change_type(name, variable, type, value) unless variable.type == type

      variable.origin ||= @origins[value]
      emit "#{variable.c} = #{value};"
      @assigned |= [variable]

      [type, value]
    end

    def change_type(name, variable, type, value)
      retype(value, variable.type) if list?(type) && list?(variable.type)
      raise Retype.new(variable.origin.node, type) if list?(type) && variable.origin&.node

      skip "`#{name}` is #{variable.type} and then #{type}"
    end

    # limit ||= 10, where the type says if it is nil
    def or_write(node)
      type, value = read(node.name)
      skip '`||=` of an unknown type' if [:any, :bool].include?(type)

      type == :nil ? write(node.name, *expr(node.value)) : [type, value]
    end

    def declare(name, type, owned: false)
      variable = Variable.new(fresh('v'), type, owned)
      hold(type, variable.c)

      @scopes.last[name] = variable
    end

    # a, b = b, a + b
    def many(node)
      right = node.value
      simple = node.lefts.all?(Prism::LocalVariableTargetNode) && !node.rest && node.rights.empty?
      skip 'uses MultiWrite' unless simple && right.is_a?(Prism::ArrayNode) && right.elements.size == node.lefts.size

      values = right.elements.map { |element| expr(element) }
      node.lefts.zip(values) { |left, value| write(left.name, *value) }

      [:nothing, nil]
    end

    def logic(node)
      left = nil
      lines, = capture { left = expr(node.left) }
      skip '`&&` or `||` gives an object' unless left.first == :bool

      @lines.concat(lines)
      _, name = temp(:bool, left.last)
      emit "if (#{'!' if node.is_a?(Prism::OrNode)}#{name}) {"

      maybe do
        type, value = expr(node.right)
        skip '`&&` or `||` gives an object' unless [:bool, :never].include?(type)

        emit "#{name} = #{value};" if type == :bool
      end
      emit '}'

      [:bool, name]
    end

    def constant(node)
      return [:float, float(FLOATS[node.slice])] if FLOATS.key?(node.slice)

      path = @program.constants.path(node, @reads)
      skip "constant `#{node.slice}` is not in the files, or has two values" unless path

      variable = @outside[path]

      variable ? temp(variable.type, variable.c) : number(@program.constants.at(path))
    end

    # The names inside the value are read from where the constant is.
    def number(constant)
      before = @reads
      @reads = constant.scope

      expr(constant.node)
    ensure
      @reads = before
    end

    def leave(node)
      list = node.arguments&.arguments || []
      skip 'returns a list' if list.size > 1

      type, value = list.empty? ? [:nil, '0'] : expr(list.first)
      give(type, value) unless type == :never

      [:never, nil]
    end

    def call_node(node)
      skip 'uses &.' if node.safe_navigation?

      list = node.arguments&.arguments || []
      return give_up if node.name == :raise && node.receiver.nil?
      return new_list(node, list) if node.name == :new && array?(node.receiver)
      return tap(node) if node.name == :tap && node.block.is_a?(Prism::BlockNode)
      return each_loop(node, true) if node.block && looped?(node)

      skip "`#{node.name}` with a block" if node.block
      return string_new(list) if node.name == :new && node.receiver&.slice == 'String'
      return math(node, list) if math?(node.receiver)
      return own(node) if own?(node)
      return [:bool, opposite(condition(node.receiver))] if node.name == :!

      small = node.receiver.is_a?(Prism::ArrayNode) && node.receiver.elements.any? && list.empty?
      return edge_of(node.name, node.receiver.elements) if small && [:max, :min].include?(node.name)

      receiver = expr(node.receiver)
      return pack(array(*receiver), list.first) if node.name == :pack && [:ints, :raw_ints].include?(receiver.first)

      args = list.map { |arg| expr(arg) }
      return string_call(node.name, receiver, args, list.first) if receiver.first == :str
      return change(node.name, receiver, args) if changes?(node.name, receiver)
      return unary(node.name, receiver) if args.empty?

      skip "`#{node.name}` with #{args.size} arguments" if args.size > 1

      binary(node.name, receiver, args.first)
    end

    # Ruby runs the method from the start, and raises.
    def give_up
      emit 'goto no;'

      [:never, nil]
    end

    # value.tap { |name| ... }
    def tap(node)
      value = expr(node.receiver)
      names = block_names(node.block)
      skip 'a block with other arguments' if names.size > 1 || node.arguments || @literals.include?(value.last)

      @scopes << {}
      @jumps << nil
      names.each { |name| write(name, *value) }
      statement(node.block.body)

      value
    ensure
      @jumps.pop
      @scopes.pop
    end

    def math?(node) = node.is_a?(Prism::ConstantReadNode) && [:Math, :Integer].include?(node.name)

    def own?(node)
      case node.receiver
      when nil, Prism::SelfNode then true
      when Prism::ConstantReadNode, Prism::ConstantPathNode then @program.constants.path(node.receiver, @reads).nil?
      else false
      end
    end

    # A call to another method of the program, straight from C to C.
    def own(node)
      receiver = node.receiver.slice unless node.receiver.nil? || node.receiver.is_a?(Prism::SelfNode)
      method = @program.find(node.name, @method, receiver)
      args = passed(method, node)
      types = args.map(&:first)
      known = types.all? { PASSED.include?(it) } && args.none? { @literals.include?(it.last) }
      skip "`#{node.name}` gets an unknown type" unless known

      types += borrowed(method, receiver)

      name, ret = @known.call(method, types)
      @calls << [method, types]
      result = fresh('t')
      hold(ret, result)
      give_up_if "!#{name}(#{['run', 'self', *args.filter_map(&:last), "&#{result}"].join(', ')})"
      reload

      [ret, result]
    end

    # The arguments, in the order of the other method.
    def passed(method, node)
      given = method.arguments.bind(node).transform_values do |one|
        next [:missing, nil] if one == :missing

        # `x: x` can be written `x:`
        type, value = expr(one.is_a?(Prism::ImplicitNode) ? one.value : one)

        type == :bool ? [:any, format(BOX[type], value)] : [type, value]
      end

      given.values_at(*method.params)
    end

    # A method on the same object reads the same instance variables, so their types are known here.
    def borrowed(method, receiver)
      @program.outside(method).map do |name|
        known = @outside.key?(name) && !(receiver && name.start_with?('@'))
        skip "`#{method.name}` reads #{name}" unless known

        @outside[name].type
      end
    end
  end
end

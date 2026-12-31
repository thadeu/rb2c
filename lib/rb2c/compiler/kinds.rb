# frozen_string_literal: true

module RB2C
  class Compiler
    # Which types to try for each argument, instance variable and constant, from what the method does with it.
    class Kinds
      NUMBERS = [:int, :float].freeze
      LISTS = [:ints, :floats].freeze
      ROWS = [:int_rows, :float_rows].freeze
      LIST_CALLS = [:[], :size, :length, :each, :sum, :count, :each_with_index, :empty?, :any?, :all?, :none?, :reduce,
                    :inject, :map, :collect, :each_slice, :max, :min, :first, :last, :pack,].freeze

      TESTS = [Prism::IfNode, Prism::UnlessNode, Prism::WhileNode, Prism::UntilNode].freeze

      def initialize(program)
        @program = program
        @found = {}
      end

      def of(method) = (method.params + @program.outside(method)).map { |name| kinds(method, name) }

      private

      def kinds(method, name, seen = [])
        key = [method.id, name]
        return NUMBERS if seen.include?(key)

        @found[key] ||= literal(name) || used(method, name, [*seen, key])
      end

      # A table says what it has: ALPHABET = '0123...' and WEIGHTS = [1, 2, 3].freeze
      def literal(name)
        return unless name.match?(/\A[A-Z]/)

        case plain(@program.constants.at(name).node)
        in Prism::StringNode then [:str]
        in Prism::ArrayNode[elements: [first, *]] then [first_item(plain(first))]
        in Prism::ArrayNode then [:ints]
        else nil
        end
      end

      def first_item(node)
        case node
        in Prism::FloatNode then :floats
        in Prism::ArrayNode[elements: [Prism::FloatNode, *]] then :float_rows
        in Prism::ArrayNode then :int_rows
        else :ints
        end
      end

      # 'text'.freeze and [1, 2].freeze
      def plain(value)
        call = value.is_a?(Prism::CallNode) && [:freeze, :b].include?(value.name)

        call && value.receiver ? value.receiver : value
      end

      def used(method, name, seen)
        kind = called(method, name) || passed(method, name, seen) || default(method, name)
        kind ||= unread?(method, name) ? [:any] : NUMBERS
        return kind if kind == [:any]

        kind + (tested?(method, name) ? [:nil] : [])
      end

      # `text: ''` and `strict: false` say it too. For a yes or a no, any object will do.
      def default(method, name)
        case method.arguments.defaults[name]
        when Prism::StringNode then [:str]
        when Prism::ArrayNode then LISTS
        when Prism::TrueNode, Prism::FalseNode then [:any]
        end
      end

      # The calls on it say what it is.
      def called(method, name)
        calls = method.calls.select { read?(it.receiver, name, method) }.map(&:name)
        return [:str] if calls.intersect?(Strings::CALLS)

        return unless calls.intersect?(LIST_CALLS)

        table?(method, name) ? ROWS : LISTS
      end

      # What the method does with an item says if it is a list too: a[i][k], a.first.size, a.map { |row| row.sum }
      def table?(method, name)
        rows = method.nodes(Prism::LocalVariableWriteNode).select { row?(it.value, name, method) }.map(&:name)

        method.calls.any? do |call|
          next true if list_call?(call) && (row?(call.receiver, name, method) || rows.include?(local(call.receiver)))

          (goes_through?(call, name, method) && row_inside?(call.block)) || gives_row?(method, name, call)
        end
      end

      def list_call?(call) = LIST_CALLS.include?(call.name)

      def local(node) = (node.name if node.is_a?(Prism::LocalVariableReadNode))

      def row?(node, name, method)
        node.is_a?(Prism::CallNode) && [:[], :first, :last].include?(node.name) && read?(node.receiver, name, method)
      end

      # a.each { }, and a.each_with_index.map { }
      def goes_through?(call, name, method)
        return false unless call.block.is_a?(Prism::BlockNode)

        from = call.receiver
        from = from.receiver if from.is_a?(Prism::CallNode) && from.name == :each_with_index

        call.name != :each_slice && read?(from, name, method)
      end

      # The first argument of the block is a list.
      def row_inside?(block)
        name = first_name(block.parameters)
        calls = []
        Program.each_node(block) { calls << it if it.is_a?(Prism::CallNode) && list_call?(it) }

        calls.any? { name ? local(it.receiver) == name : it.receiver.is_a?(Prism::ItLocalVariableReadNode) }
      end

      def first_name(list)
        first = list.parameters&.requireds&.first if list.is_a?(Prism::BlockParametersNode)

        first.name if first.is_a?(Prism::RequiredParameterNode)
      end

      # dot(a[i], b), where the other method takes a list.
      def gives_row?(method, name, call)
        param = place(method, call) { row?(it, name, method) } or return false

        kinds(*param, [[method.id, name]]).intersect?(LISTS)
      end

      # The method gives it to another one, which knows more.
      def passed(method, name, seen)
        found = method.calls.lazy.filter_map do |call|
          param = place(method, call) { read?(it, name, method) }

          kinds(*param, seen) - [:nil] if param
        end

        found.find { it != NUMBERS && it != [:any] }
      end

      # The other method, and the name of the argument there.
      def place(method, call)
        return unless call.arguments

        receiver = call.receiver&.slice unless call.receiver.is_a?(Prism::SelfNode)
        other = @program.find(call.name, method, receiver)
        place, = other.arguments.bind(call).find { |_, node| node != :missing && yield(node) }

        [other, place] if other.params.include?(place)
      rescue Skip
        nil
      end

      # An argument that the method never reads can be any object.
      def unread?(method, name)
        types = [Prism::LocalVariableReadNode, Prism::LocalVariableOperatorWriteNode, Prism::LocalVariableOrWriteNode]

        method.params.include?(name) && method.nodes(*types).none? { it.name == name }
      end

      # `if x`, `x && y`, `x.nil?` and `x ||= 1` say that it can be nil.
      def tested?(method, name)
        found = method.nodes(*TESTS).map(&:predicate)
        found += method.nodes(Prism::AndNode, Prism::OrNode).flat_map { [it.left, it.right] }
        found += method.calls.select { [:nil?, :!].include?(it.name) }.map(&:receiver)

        found.any? { read?(it, name, method) } || method.nodes(Prism::LocalVariableOrWriteNode).any? { it.name == name }
      end

      def read?(node, name, method)
        case node
        when Prism::LocalVariableReadNode, Prism::InstanceVariableReadNode then node.name == name
        when Prism::ConstantReadNode, Prism::ConstantPathNode then @program.constants.path(node, method.scope) == name
        else false
        end
      end
    end
  end
end

# frozen_string_literal: true

module RB2C
  # Which types to try for each argument, instance variable and constant, from what the method does with it.
  class Kinds
    NUMBERS = [:int, :float].freeze
    LISTS = [:ints, :floats].freeze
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
      in Prism::ArrayNode[elements: [Prism::FloatNode, *]] then [:floats]
      in Prism::ArrayNode then [:ints]
      else nil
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

      LISTS if calls.intersect?(LIST_CALLS)
    end

    # The method gives it to another one, which knows more.
    def passed(method, name, seen)
      found = method.calls.lazy.filter_map do |call|
        param = place(method, name, call)

        kinds(*param, seen) - [:nil] if param
      end

      found.find { it != NUMBERS && it != [:any] }
    end

    # The other method, and the name of the argument there.
    def place(method, name, call)
      return unless call.arguments

      receiver = call.receiver&.slice unless call.receiver.is_a?(Prism::SelfNode)
      other = @program.find(call.name, method, receiver)
      place, = other.arguments.bind(call).find { |_, node| node != :missing && read?(node, name, method) }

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

# frozen_string_literal: true

module RB2C
  class Compiler
    # The constants of the files, found as Ruby finds them: from the place that reads one, and then outwards.
    # What an ancestor has, or what is outside of the files, is not found, and then the method stays in Ruby.
    class Constants
      # `sure` is false inside an `if` or a block, where the line can be one that never runs.
      Value = Data.define(:node, :scope, :sure)

      WRITES = [Prism::ConstantOrWriteNode, Prism::ConstantAndWriteNode, Prism::ConstantOperatorWriteNode,
                Prism::ConstantTargetNode,].freeze
      PATHS = [Prism::ConstantPathWriteNode, Prism::ConstantPathOrWriteNode, Prism::ConstantPathAndWriteNode,
               Prism::ConstantPathOperatorWriteNode,].freeze

      CALLS = [:+, :-, :*, :/, :**, :-@, :<<].freeze

      def initialize
        @found = {}
        @modules = {}
      end

      def add_module(scope)
        @modules[scope.join('::')] = true

        scope
      end

      # A constant with two values is no constant for the C. One of `class << self` counts as that, because it hides the
      # one of the class.
      def add(node, scope, sure, singleton)
        case node
        when Prism::ConstantWriteNode
          value = Value.new(node: node.value, scope:, sure:)

          singleton ? 2.times { set(node.name, scope, nil) } : set(node.name, scope, value)
        when *WRITES then 2.times { set(node.name, scope, nil) }
        when *PATHS then 2.times { set(node.target.slice, scope, nil) }
        end
      end

      # The full name of the constant that `node` reads in `scope`, or nil.
      def path(node, scope)
        first, *rest = node.slice.split('::')
        name = nearest(first, scope) or return
        name = [name, *rest].join('::')

        name.to_sym if @found[name]&.size == 1
      end

      def at(path) = @found[path.to_s].first

      # `1024 * 4` goes into the C as it is.
      def number?(node, scope, seen = [])
        case node
        when Prism::IntegerNode, Prism::FloatNode then true
        when Prism::ConstantReadNode, Prism::ConstantPathNode then named?(path(node, scope), seen)
        when Prism::ParenthesesNode
          node.body.is_a?(Prism::StatementsNode) && node.body.body.all? { number?(it, scope, seen) }
        when Prism::CallNode
          parts = [node.receiver, *node.arguments&.arguments]

          CALLS.include?(node.name) && parts.all? { number?(it, scope, seen) }
        else false
        end
      end

      private

      # `X = Other::X` can go around without an end.
      def named?(path, seen)
        return false if path.nil? || seen.include?(path)

        at(path).sure && number?(at(path).node, at(path).scope, [*seen, path])
      end

      def nearest(name, scope)
        names = scope.size.downto(0).map { |size| [*scope.first(size), name].join('::') }

        names.find { @found.key?(it) || @modules.key?(it) }
      end

      def set(name, scope, value) = (@found[[*scope, name].join('::')] ||= []) << value
    end
  end
end

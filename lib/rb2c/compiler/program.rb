# frozen_string_literal: true

require 'prism'
require 'rb2c/compiler/arguments'
require 'rb2c/compiler/constants'
require 'rb2c/error'

module RB2C
  class Compiler
    # Why a method stays in Ruby.
    class Skip < StandardError
      # A large app has 90,000 of them, and nobody reads where they come from. Ruby makes no list when there is one.
      def backtrace = []
    end

    # A method as written: `key` is its owner, "Work." for `def self.x` of Work and "Work#" for a normal method.
    # `place` is where the C goes in: :hook takes the place of the method, and :inside is a line at its start.
    # `found` keeps what `nodes` found: the same method is read hundreds of times.
    Definition = Data.define(:id, :key, :scope, :name, :node, :arguments, :file, :place, :both, :ruby, :found) do
      def singleton? = key.end_with?('.')
      def title = "#{key}#{name}"
      def params = arguments.names

      # Without the ones inside a `raise`, which the C never runs.
      def nodes(*types)
        found[types] ||= all.select { |one| types.any? { one.is_a?(it) } }.freeze
      end

      def calls = nodes(Prism::CallNode)

      # Each method has its own number. To compare all of its parts would be slow.
      def ==(other) = other.is_a?(self.class) && id == other.id
      def eql?(other) = self == other
      def hash = id.hash

      private

      def all
        found[:all] ||= [].tap { |list| Program.each_node(node.body) { list << it } if node.body }
      end
    end

    # Every method and every constant of the files.
    class Program
      # Inside these, a line can be one that never runs, or that runs in another place.
      MAYBE = [Prism::IfNode, Prism::UnlessNode, Prism::CaseNode, Prism::CaseMatchNode, Prism::BeginNode, Prism::BlockNode,
               Prism::RescueModifierNode, Prism::AndNode, Prism::OrNode,].freeze

      attr_reader :methods, :files, :constants

      def self.each_node(node, &)
        return if node.is_a?(Prism::CallNode) && node.name == :raise && node.receiver.nil?

        yield node
        node.compact_child_nodes.each { |child| each_node(child, &) }
      end

      def initialize(paths)
        @methods = []
        @outside = {}
        @used = []
        @functions = []
        @named = []
        @extended = []
        @mixed = []
        @constants = Constants.new
        @sure = true

        @files = paths.to_h { |path| [path, read(path)] }

        # `module_function :name` copies the method, and the copy could not find the Ruby one
        @methods.map! { |method| @named.include?(method.key.chop) ? method.with(place: nil) : method }
        @by_title = @methods.group_by(&:title)
        @by_name = @methods.group_by(&:name)
      end

      # The method that a call reaches, when there can be only one.
      def find(name, from, receiver = nil)
        raise Skip, "calls `#{name}`, which stays in Ruby" unless @by_name.key?(name)

        keys = receiver ? receivers(from, receiver) : own_keys(from)
        found = keys.lazy.filter_map { |key| @by_title["#{key}#{name}"] }.first
        raise Skip, "calls `#{name}`, which stays in Ruby" unless found

        raise Skip, "`#{name}` is defined more than once" if many?(found, receiver)
        raise Skip, "`#{name}` of another file can be another one" if far?(found.first, from, receiver)

        found.first
      end

      # What a method reads and does not get as an argument, with the methods that it calls: instance variables of the
      # same object, and constants that are not a plain number. Their types are part of the variant, as those of the
      # arguments.
      def outside(method)
        @outside[method.id] ||= begin
          ivars = reached(method, false).flat_map { it.nodes(Prism::InstanceVariableReadNode) }.map(&:name)

          (ivars + reached(method, true).flat_map { constants_of(it) }).uniq
        end
      end

      # The C that gives the value of an instance variable or of a constant.
      def source(name)
        return %[rb2c_ivar(self, rb_intern("#{name}"))] if name.start_with?('@')

        @used |= [name]
        "rb2c_const(#{@used.index(name)})"
      end

      def constant_table
        rows = @used.map { %(  {"#{it}", 0},) }.join("\n")

        "static struct rb2c_constant { const char *path; VALUE value; } constants[] = {\n#{rows}\n  {0}\n};\n"
      end

      private

      def read(path)
        source = File.binread(path)
        result = Prism.parse(source)
        raise Error, "#{path}: #{result.errors.first.message}" if result.failure?

        @ruby = marked(result.comments)
        walk(result.value.statements, [], path, false)

        source
      end

      # A method outside of every class comes last. When the class has a parent or a module, that one can have the name
      # too, and it can be in a gem.
      def own_keys(from) = @mixed.include?(from.scope.join('::')) ? [from.key] : [from.key, 'Object#'].uniq

      # The lines with `# rb2c: ruby`, and the ones below, until the comment ends.
      def marked(comments)
        comments.each_with_object({}) do |comment, lines|
          line = comment.location.start_line

          lines[line] = true if comment.slice.match?(/\A#\s*rb2c:\s*ruby\b/) || (lines[line - 1] && !comment.trailing?)
        end
      end

      # `class Job` can be there already with a parent, when a gem has it. In one file, people know what they call.
      def far?(found, from, receiver)
        receiver.nil? && found.key == 'Object#' && from.key != 'Object#' && found.file != from.file
      end

      # Defined twice, or a subclass can have its own.
      def many?(found, receiver)
        found.size > 1 || (!found.first.singleton? && !receiver && @by_name[found.first.name].size > 1)
      end

      def constants_of(method)
        nodes = method.nodes(Prism::ConstantReadNode, Prism::ConstantPathNode).reject { FLOATS.key?(it.slice) }

        nodes.reject { @constants.number?(it, method.scope) }.filter_map { @constants.path(it, method.scope) }
      end

      def reached(method, everywhere, seen = [])
        return seen if seen.include?(method)

        seen << method

        method.calls.each do |call|
          case call.receiver
          when nil, Prism::SelfNode then receiver = nil
          when Prism::ConstantReadNode, Prism::ConstantPathNode then receiver = call.receiver.slice
          else next
          end

          reached(find(call.name, method, receiver), everywhere, seen) if receiver.nil? || everywhere
        rescue Skip
          next
        end

        seen
      end

      def receivers(from, receiver)
        from.scope.size.downto(0).flat_map do |size|
          name = [*from.scope.first(size), receiver].join('::')

          @extended.include?(name) || @functions.include?(name) ? ["#{name}.", "#{name}#"] : ["#{name}."]
        end
      end

      def walk(node, scope, path, singleton)
        return unless node

        node.compact_child_nodes.each { |child| visit(child, scope, path, singleton) }
      end

      def visit(node, scope, path, singleton)
        case node
        when Prism::ModuleNode, Prism::ClassNode
          walk(node.body, enter(node, scope), path, false)
        when Prism::SingletonClassNode
          walk(node.body, scope, path, true)
        when Prism::DefNode
          define(node, scope, path, singleton)
        when Prism::CallNode
          module_call(node, scope.join('::'))
          maybe(node) { walk(node, scope, path, singleton) }
        else
          @constants.add(node, scope, @sure, singleton)
          maybe(node) { walk(node, scope, path, singleton) }
        end
      end

      def maybe(node)
        before = @sure
        @sure = false if MAYBE.any? { node.is_a?(it) }

        yield
      ensure
        @sure = before
      end

      def enter(node, scope)
        inside = [*scope, node.constant_path.slice]
        @mixed << inside.join('::') if node.is_a?(Prism::ClassNode) && node.superclass

        @constants.add_module(inside)
      end

      # The two ways to call a method of a module on the module itself.
      def module_call(node, scope)
        return unless node.receiver.nil?

        case node.name
        when :include, :prepend then @mixed << scope
        when :extend then (own_module?(node) ? @extended : @mixed) << scope
        when :module_function then (node.arguments ? @named : @functions) << scope
        end
      end

      def own_module?(node) = node.arguments&.arguments&.all?(Prism::SelfNode)

      # The mark is on the line of the `def`, or above it.
      def ruby?(node)
        line = node.location.start_line

        @ruby.key?(line) || @ruby.key?(line - 1)
      end

      def define(node, scope, path, singleton)
        single = singleton || node.receiver.is_a?(Prism::SelfNode)
        owner = scope.empty? ? 'Object' : scope.join('::')

        key = "#{owner}#{single ? '.' : '#'}"

        arguments = Arguments.new(node.parameters)
        place = arguments.simple? ? :hook : :inside
        place = nil if singleton && node.receiver

        @methods << Definition.new(id: @methods.size, key:, scope:, name: node.name, node:, arguments:, found: {},
                                   place:, file: path, both: !single && @functions.include?(owner), ruby: ruby?(node))
      end
    end
  end
end

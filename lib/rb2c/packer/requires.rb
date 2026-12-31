# frozen_string_literal: true

require 'prism'

module RB2C
  class Packer
    # What one file asks for: other files of the app, libraries, and the folder where it is.
    class Requires < Prism::Visitor
      PROGRAM = [:$0, :$PROGRAM_NAME].freeze
      PLACES = [:dirname, :expand_path, :realpath, :join].freeze

      # files: paths of require_relative. names: what `require` gets. reason: why the file needs all of its folder.
      attr_reader :files, :names, :reason

      def initialize(path)
        @path = path
        @files = []
        @names = []
        result = Prism.parse_file(path)

        # A template of a generator ends in .rb too
        result.value.accept(self) if result.success?

        super()
      end

      def visit_call_node(node)
        # `if __FILE__ == $0` only asks which file is the program
        return if node.name == :== && [node.receiver, node.arguments&.arguments&.first].any? { program?(it) }

        case node.receiver
        when nil then own_call(node)
        when Prism::ConstantReadNode then place_call(node)
        end

        super
      end

      def visit_source_file_node(node) = folder(node, '__FILE__')

      private

      def program?(node) = node.is_a?(Prism::GlobalVariableReadNode) && PROGRAM.include?(node.name)

      def own_call(node)
        list = node.arguments&.arguments || []

        case node.name
        when :__dir__ then folder(node, '__dir__')
        when :load then folder(node, 'load')
        when :require_relative then text(node, list.first) { near(it) }
        when :require then text(node, list.first) { library(node, it) }
        when :autoload then text(node, list[1]) { library(node, it) }
        end
      end

      # File.dirname($0)
      def place_call(node)
        return unless node.receiver.name == :File && PLACES.include?(node.name)

        folder(node, '$0') if node.arguments&.arguments&.any? { program?(it) }
      end

      # A name that is only known when the program runs can be any file of the folder.
      def text(node, argument)
        return folder(node, "#{node.name} with an expression") unless argument.is_a?(Prism::StringNode)

        yield argument.unescaped
      end

      def near(name)
        path = File.expand_path(name, File.dirname(@path))

        # Without a file, Ruby raises when it gets there, as it does now
        found = [path, "#{path}.rb", "#{path}.so", "#{path}.bundle"].find { File.file?(it) }
        @files << File.realpath(found) if found
      end

      def library(node, name)
        name.start_with?('.', '/') ? folder(node, "#{node.name} '#{name}'") : @names << name
      end

      def folder(node, what)
        return if @reason

        @reason = "#{File.basename(@path)}:#{node.location.start_line} uses #{what}"
      end
    end
  end
end

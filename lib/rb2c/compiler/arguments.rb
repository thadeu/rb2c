# frozen_string_literal: true

require 'prism'

module RB2C
  class Compiler
    # The arguments of a `def`: required ones, ones with a default, and keywords. Ruby takes a call apart, makes the
    # defaults and raises the errors, and the C gets one value for each name. A call from C to C has no Ruby in the
    # middle, so `bind` does that part. The rest stays in Ruby: `*list`, `**options`, `&block` and `(a, b)`.
    class Arguments
      KEYWORDS = [Prism::RequiredKeywordParameterNode, Prism::OptionalKeywordParameterNode].freeze
      KNOWN = [Prism::RequiredParameterNode, Prism::OptionalParameterNode, *KEYWORDS].freeze

      # What a function in C can take, less `self` and the module
      MOST = 13

      # `def x(if: 1)` is fine, but no line of the method can read it by its name.
      WORDS = '__ENCODING__ __FILE__ __LINE__ BEGIN END alias and begin break case class def do else elsif end ' \
              'ensure false for if in module next nil not or redo rescue retry return self super then true undef ' \
              'unless until when while yield'.split.map(&:to_sym).freeze

      # What a call gives without saying how many
      SPREAD = [Prism::SplatNode, Prism::ForwardingArgumentsNode, Prism::AssocSplatNode].freeze

      attr_reader :names, :defaults

      def initialize(list)
        @list = list ? list.compact_child_nodes : []
        known = @list.select { |one| KNOWN.any? { one.is_a?(it) } }

        @places = known.reject { |one| KEYWORDS.any? { one.is_a?(it) } }
        @keywords = known - @places
        @names = known.map(&:name)
        @defaults = known.select { it.respond_to?(:value) }.to_h { [it.name, it.value] }
      end

      # Then Ruby can call the C without a line of Ruby.
      def simple? = @list.all?(Prism::RequiredParameterNode)

      def why_not
        return '`*list`, `**options`, `&block` or `(a, b)`' if @names.size < @list.size || after_default?
        return "more than #{MOST} arguments" if @names.size > MOST

        'an argument with the name of another one, or of a word of Ruby' if @names.uniq.size < @names.size ||
                                                                            @names.intersect?(WORDS)
      end

      # What a call in the code gives to each name: a node, or :missing.
      def bind(call)
        list, pairs = split(call)
        wrong! if list.size > @places.size
        given = list.zip(@places).map { |node, place| [place.name, node] } + pairs.map { [key(it), it.value] }
        wrong! if given.uniq(&:first).size < given.size

        complete(given.to_h)
      end

      private

      def wrong! = raise(Skip, 'wrong number of arguments')

      def complete(given)
        @defaults.each_key { |name| given[name] ||= :missing }
        wrong! if (@names - given.keys).any?

        given
      end

      # def x(a, b = 1, c)
      def after_default?
        @places.map { it.is_a?(Prism::OptionalParameterNode) }.each_cons(2).any?([true, false])
      end

      def split(call)
        list = call.arguments&.arguments || []
        list, pairs = list.last.is_a?(Prism::KeywordHashNode) ? [list[0..-2], list.last.elements] : [list, []]
        raise Skip, 'gives `*list`, `**options` or `...`' if [*list, *pairs].any? { SPREAD.include?(it.class) }

        [list, pairs]
      end

      # Only a keyword of the method: another one is a hash, or an error.
      def key(pair)
        name = pair.key.unescaped.to_sym if pair.key.is_a?(Prism::SymbolNode)
        raise Skip, 'gives a hash' unless @keywords.any? { it.name == name }

        name
      end
    end
  end
end

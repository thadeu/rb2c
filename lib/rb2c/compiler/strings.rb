# frozen_string_literal: true

module RB2C
  class Compiler
    # Strings as bytes. A string that the C makes is its own until the `return`. A string of the user can only change
    # with `setbyte`, and the C notes each old byte: when it gives up, it puts them back.
    module Strings
      # A method that calls one of these on an argument gets a String.
      CALLS = [:getbyte, :setbyte, :bytesize, :each_byte, :bytes, :byteslice, :b, :unpack].freeze

      PACKS = /\A(x?)([CcnNvV])\*\z/
      ENCODINGS = { 'UTF-8' => 'rb_utf8_encoding()', 'BINARY' => 'rb_ascii8bit_encoding()',
                    'ASCII-8BIT' => 'rb_ascii8bit_encoding()', 'US-ASCII' => 'rb_usascii_encoding()', }.freeze

      private

      # Other code can share the bytes of a string, so the next `setbyte` has to look again.
      def forget_ready = @writes && emit('ready = 0;')

      def own!(value)
        @owned << value.last

        value
      end

      def owned?(value) = @owned.include?(value)

      # A new value from a function of head.c, or a call that gives up.
      def ask(type, function, *args)
        name = fresh('t')
        hold(type, name)
        give_up_if "!#{function}(#{[*args, "&#{name}"].join(', ')})"

        [type, name]
      end

      def literal(node)
        encoding = ENCODINGS[node.unescaped.encoding.to_s] or skip 'uses a text'
        bytes = node.unescaped.bytes.map { format('\\%03o', it) }.join

        temp(:str, %[rb_enc_str_new("#{bytes}", #{node.unescaped.bytesize}, #{encoding})])
      end

      # A literal is only for an operation. To return it, the C would need the same object that Ruby has.
      def string_node(node)
        value = literal(node)
        @literals << value.last

        value
      end

      def string_new(list)
        skip 'String.new with a text' if list.size > 1
        return own!(temp(:str, 'rb_str_new(0, 0)')) if list.empty?

        pairs = list.first.is_a?(Prism::KeywordHashNode) ? list.first.elements : []
        only = pairs.size == 1 && pairs.first.is_a?(Prism::AssocNode) && pairs.first.key.slice == 'capacity:'
        skip 'String.new with a text' unless only

        type, size = expr(pairs.first.value)
        skip 'a capacity that is not an integer' unless type == :int
        give_up_if "#{size} < 0 || #{size} > INT32_MAX"

        own!(temp(:str, "rb_str_buf_new(#{size})"))
      end

      # `node` is the first argument as it is written, for the format of `unpack`.
      def string_call(name, string, args, node = nil)
        text = string.last

        case [name, args.map(&:first)]
        in [:getbyte, [:int]] then ask(:int, 'rb2c_byte', text, args[0].last)
        in [:setbyte, [:int, :int]] then set_byte(text, *args)
        in [:bytesize, []] then temp(:int, "RSTRING_LEN(#{text})")
        in [:empty?, []] then temp(:bool, "RSTRING_LEN(#{text}) == 0")
        in [:<<, [:int]] then add_to(string) { give_up_if "!rb2c_push(#{text}, #{args[0].last})" }
        in [:<<, [:str]] then add_to(string) { give_up_if "!rb2c_append(#{text}, #{args[0].last})" }
        in [:== | :!=, [:str]] then equal_texts(name, text, args[0].last)
        in [:unpack, _] then unpack(text, node)
        else made(name, text, args)
        end
      end

      # What gives a new string or list, or has to read the encoding.
      def made(name, text, args)
        forget_ready

        case [name, args.map(&:first)]
        in [:size | :length, []] then temp(:int, "rb_str_strlen(#{text})")
        in [:bytes, []] then own!(temp(:ints, "rb2c_bytes(#{text})"))
        in [:b, []] then own!(temp(:str, "rb_str_new(RSTRING_PTR(#{text}), RSTRING_LEN(#{text}))"))
        in [:dup | :+@, []] then own!(ask(:str, 'rb2c_dup', text))
        in [:reverse, []] then own!(ask(:str, 'rb2c_reverse', text))
        in [:+, [:str]] then own!(ask(:str, 'rb2c_plus', text, args[0].last))
        in [:*, [:int]] then own!(ask(:str, 'rb2c_times', text, args[0].last))
        in [:[], [:int]] then own!(ask(:str, 'rb2c_char', text, args[0].last))
        in [:byteslice, [:int, :int]] then own!(ask(:str, 'rb2c_slice', text, *args.map(&:last)))
        else skip "calls `#{name}` of a String"
        end
      end

      def set_byte(text, place, value)
        give_up_if "!rb2c_set(run, &ready, #{text}, #{place.last}, #{value.last}, #{owned?(text)})"

        value
      end

      def add_to(string)
        skip 'changes a String that is not its own' unless owned?(string.last)

        forget_ready
        yield

        string
      end

      def equal_texts(name, left, right)
        forget_ready

        temp(:bool, "rb_str_equal(#{left}, #{right}) #{name == :== ? '==' : '!='} Qtrue")
      end

      def pack_format(node)
        text = node.is_a?(Prism::StringNode) ? node.unescaped : ''

        PACKS.match(text)&.captures || skip('a pack with another format')
      end

      def pack(list, node)
        zero, letter = pack_format(node)

        own!(ask(:str, 'rb2c_pack', list, "'#{letter}'", zero == 'x' ? 1 : 0))
      end

      def unpack(text, node)
        zero, letter = pack_format(node)
        skip 'a pack with another format' if zero == 'x' || letter == 'c'

        own!(temp(:ints, "rb2c_unpack(#{text}, '#{letter}')"))
      end
    end
  end
end

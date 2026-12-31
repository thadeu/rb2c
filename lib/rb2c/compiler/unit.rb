# frozen_string_literal: true

require 'rb2c/compiler'
require 'rb2c/compiler/kinds'

module RB2C
  class Compiler
    # Picks what to compile, and writes the C file and the Ruby that uses it.
    class Unit
      # A recursion needs a type before its first return.
      class Guess < StandardError
        attr_reader :key

        def initialize(key)
          @key = key
          super('needs a guess')
        end
      end

      # More variants than this would be a very large file for one method.
      MOST = 64

      # Its time has to be the same for every value. With another name, only its author knows: `# rb2c: ruby`.
      SECRET = /secure|constant_time|fixed_length/

      TEST = { int: 'FIXNUM_P(%s)', float: 'RB_FLOAT_TYPE_P(%s)',
               ints: 'rb2c_list(%s, true)', floats: 'rb2c_list(%s, false)',
               int_rows: 'rb2c_table(%s, true)', float_rows: 'rb2c_table(%s, false)',
               str: 'rb2c_text(%s)', nil: 'NIL_P(%s)', any: 'true', }.freeze

      OPEN = { int: 'FIX2LONG(%s)', float: 'RFLOAT_VALUE(%s)', ints: '%s', floats: '%s',
               int_rows: '%s', float_rows: '%s', str: '%s', nil: '0', any: '%s', }.freeze

      attr_reader :program, :skipped

      def initialize(paths)
        @program = Program.new(paths)
        @kinds = Kinds.new(@program)
        @done = {}
        @progress = {}
        @guess = {}
        @skipped = {}
        @open = []

        @program.methods.each { |method| try(method) }
        prune
      end

      # Methods where C pays for the jump into it: the ones with a loop, or that call themselves.
      def entries
        @entries ||= called_by_ruby.select { |method, list| method.place && list.any? { heavy?(it) } }
      end

      # What only C gives to C.
      INSIDE = [:missing, *Lists::RAW.values].freeze

      # Ruby gives all the arguments, also the ones with a default.
      def called_by_ruby = variants.reject { it.types.intersect?(INSIDE) }.group_by(&:method)

      def variants = @done.values.grep(Variant)
      def compiled = variants.map(&:method).uniq

      def c_code
        list = needed

        calls = entries.map { |method, found| entry(method, found) }
        methods = [*list.map { "#{prototype(it)};" }, *list.map { guarded(it) }, *calls]

        # After the methods, because they say which constants they use
        [part('head'), @program.constant_table, part('values'), part('lists'), *methods, table, part('hook')].join("\n")
      end

      # The same source, with a call around each compiled `def`. No line moves.
      def ruby_code(path)
        source = @program.files.fetch(path).dup
        parts = entries.keys.each_with_index.flat_map do |method, index|
          method.file == path ? around(method, index) : []
        end

        # From the end to the start, so that the places before do not move
        parts.sort.reverse_each { |place, text| source.bytesplice(place, 0, text) }

        source
      end

      private

      # The places in the file, and what goes there.
      def around(method, index)
        from, to = method.node.location.then { [it.start_offset, it.end_offset] }
        return [[from, "RB2C.hook(self, #{index}, "], [to, ')']] if method.place == :hook

        [[from, 'RB2C.keep('], [to, ')'], *inside(method.node, ['self', *method.params].join(', '), index)]
      end

      # Ruby reads the arguments, and the first line gives them to the C.
      def inside(node, args, index)
        line = "__rb2c = ::RB2C.try_#{index}(#{args}); return __rb2c unless ::RB2C::STAY.equal?(__rb2c); ".b
        return [[node.body.location.start_offset, "(#{line}"], [node.body.location.end_offset, ')']] if node.equal_loc

        [[(node.rparen_loc || node.parameters.location).end_offset, "; #{line}"]]
      end

      def try(method)
        check(method)
        lists = @kinds.of(method)
        raise Skip, 'too many arguments and variables' if lists.map(&:size).reduce(1, :*) > MOST

        choices = lists.empty? ? [[]] : lists.first.product(*lists.drop(1))
        errors = choices.filter_map { |types| failure(method, types) }

        @skipped[method] = errors.first if errors.size == choices.size
      rescue Skip => e
        @skipped[method] = e.message
      end

      def failure(method, types)
        known(method, types)
        nil
      rescue Skip => e
        e.message
      end

      def check(method)
        node = method.node
        raise Skip, 'the owner is not self' if node.receiver && !node.receiver.is_a?(Prism::SelfNode)
        raise Skip, 'empty' unless node.body
        raise Skip, 'the code says `# rb2c: ruby`' if method.ruby
        raise Skip, 'compares a secret' if method.name.match?(SECRET)

        why = method.arguments.why_not
        raise Skip, why if why
      end

      # The C name and the type of a variant, compiled now if it is new.
      def known(method, types)
        key = [method.id, types]
        raise Skip, @done[key] if @done[key].is_a?(String)
        return [@done[key].name, @done[key].ret] if @done[key]
        return [Compiler.name(method, types), recursive(key)] if @open.include?(key)
        raise Skip, 'wrong number of arguments' unless method.params.size + @program.outside(method).size == types.size

        check(method)
        variant = compile(method, types, key)
        @done[key] = variant

        [variant.name, variant.ret]
      rescue Skip => e
        @done[key] ||= e.message unless @open.include?(key)
        raise
      end

      # The type of a call to itself is not known before the first return, so then it is a guess.
      def recursive(key)
        @used << key

        @progress[key] || @guess[key] || raise(Guess, key)
      end

      def compile(method, types, key)
        @used ||= []
        @open << key

        begin
          return attempt(method, types, key)
        rescue Guess => e
          raise unless e.key == key
        end

        guess(method, types, key)
      ensure
        @open.delete(key)
      end

      def guess(method, types, key)
        errors = [:int, :float, :bool].map do |type|
          @guess[key] = type
          @progress.delete(key)

          return attempt(method, types, key)
        rescue Skip => e
          e
        end

        raise errors.first
      end

      def attempt(method, types, key)
        write(method, types, key, true)
      rescue Skip => e
        @progress.delete(key)

        begin
          write(method, types, key, false)
        rescue Skip
          raise e
        end
      end

      def write(method, types, key, raw)
        seen = nil
        compiler = Compiler.new(@program, method, types, method(:known), raw:)
        variant = compiler.call { |type| seen = @progress[key] ||= type }
        expected = @guess[key] || seen
        raise Skip, 'a recursion with two types' if @used.include?(key) && variant.ret != expected

        variant
      end

      # A variant goes away when one that it calls did not compile.
      def prune
        loop do
          bad = @done.select { |_, one| one.is_a?(Variant) && !called(one).all?(Variant) }
          break if bad.empty?

          bad.each_key { |key| @done[key] = 'calls a method that stays in Ruby' }
        end
      end

      def called(variant) = variant.calls.map { |method, types| @done[[method.id, types]] }

      def heavy?(variant, seen = [])
        return true if variant.loops || seen.include?(variant)

        called(variant).any? { heavy?(it, [*seen, variant]) }
      end

      # The variants of the entries, and all that they call.
      def needed
        list = entries.values.flatten

        loop do
          more = (list + list.flat_map { called(it) }).uniq
          return list if more.size == list.size

          list = more
        end
      end

      def part(name) = File.read("#{__dir__}/c/#{name}.c")

      # A recursion that goes too deep gives up, and then Ruby raises its SystemStackError.
      def guarded(variant)
        check = recursive?(variant) ? 'if (RB_UNLIKELY(ruby_stack_check())) return false;' : ''

        variant.code.sub("  #{GUARD}\n") { check.empty? ? '' : "  #{check}\n" }
      end

      def recursive?(variant, from = variant, seen = [])
        called(from).any? do |one|
          one.equal?(variant) || (!seen.include?(one) && recursive?(variant, one, seen << one))
        end
      end

      def prototype(variant)
        types = (variant.types.first(variant.method.params.size) - [:missing]).map { C[it] }
        list = ['struct rb2c_run *run', 'VALUE self', *types, "#{C[variant.ret]} *"]

        "static bool #{variant.name}(#{list.join(', ')})"
      end

      # What Ruby calls: it looks at the arguments, runs the C for them, or goes back to the Ruby method.
      def entry(method, found)
        names = method.params.each_index.map { "a#{it}" }
        index = entries.keys.index(method)
        inside = method.place == :inside
        ruby = "rb2c_ruby(self, #{index}#{", #{names.size}, (VALUE[]){#{names.empty? ? '0' : names.join(', ')}}"})"

        <<~TEXT
          static VALUE entry_#{index}(#{[*('VALUE rb2c' if inside), 'VALUE self', *names.map { "VALUE #{it}" }].join(', ')})
          {
            struct rb2c_run run = {0};

          #{found.map { attempt_c(it, names) }.join("\n")}

          ruby:
            if (RB_UNLIKELY(run.strings != 0)) rb2c_undo(&run);

            return #{inside ? 'rb2c_stay' : ruby};
          }
        TEXT
      end

      def attempt_c(variant, names)
        outside = @program.outside(variant.method).map { @program.source(it) }
        tests = variant.types.zip(names + outside).map { |type, name| format(TEST[type], name) } - ['true']
        args = variant.types.zip(names).filter_map { |type, name| format(OPEN[type], name) if name }

        <<-TEXT
  if (#{tests.empty? ? 'true' : tests.join(' && ')}) {
    #{C[variant.ret]} ret;

    if (#{variant.name}(#{['&run', 'self', *args, '&ret'].join(', ')})) return #{format(BOX[variant.ret], 'ret')};

    goto ruby;
  }
        TEXT
      end

      def inside_row(method, index)
        %(  {"try_#{index}", 0, (VALUE (*)())entry_#{index}, #{method.params.size + 1}, 0, 0},)
      end

      def table
        rows = entries.keys.each_with_index.map do |method, index|
          next inside_row(method, index) if method.place == :inside

          code = "(VALUE (*)())entry_#{index}, #{method.params.size}, #{method.node.receiver ? 1 : 0}, " \
                 "#{method.both ? 1 : 0}"

          %(  {"#{method.name}", "__rb2c_#{index}_#{method.name}", #{code}},)
        end

        <<~TEXT
          static struct rb2c_method {
            const char *name, *original;
            VALUE (*code)();
            int argc, singleton, both;
            ID id;
          } methods[] = {
          #{rows.join("\n")}
            {0}
          };
        TEXT
      end
    end
  end
end

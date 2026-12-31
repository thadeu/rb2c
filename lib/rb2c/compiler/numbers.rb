# frozen_string_literal: true

module RB2C
  class Compiler
    # What Integer, Float, Math and a list of numbers can do, with the results that Ruby gives.
    module Numbers
      CHECKED = { :+ => 'add', :- => 'sub', :* => 'mul' }.freeze
      COMPARE = [:<, :<=, :>, :>=, :==, :!=].freeze
      TESTS = { zero?: '== 0', positive?: '> 0', negative?: '< 0' }.freeze
      MATH = [:sin, :cos, :tan, :atan, :exp, :tanh, :sinh, :cosh, :cbrt].freeze

      private

      def binary(name, left, right)
        types = [left.first, right.first]
        return at(left, right) if name == :[] && list?(types.first)

        deeper(left.last) if name == :[]
        return round(left, right) if name == :round && types.last == :int
        return compare(name, left, right) if COMPARE.include?(name)
        return integers(name, left.last, right.last) if types == [:int, :int]
        return floats(name, as_float(*left), as_float(*right), types) if (types - [:int, :float]).empty?

        skip "`#{name}` of #{types.join(' and ')}"
      end

      def integers(name, left, right)
        case name
        when :+, :-, :*
          _, result = temp(:int, '0')
          give_up_if "__builtin_#{CHECKED[name]}_overflow(#{left}, #{right}, &#{result})"

          [:int, result]
        when :/, :div then divide('rb2c_div', left, right)
        when :%, :modulo then divide('rb2c_mod', left, right)
        when :**
          _, result = temp(:int, '0')
          give_up_if "!rb2c_pow(#{left}, #{right}, &#{result})"

          [:int, result]
        when :fdiv then temp(:float, "#{as_float(:int, left)} / #{as_float(:int, right)}")
        when :&, :|, :^ then temp(:int, "#{left} #{name} #{right}")
        when :<<
          _, result = temp(:int, '0')
          give_up_if "#{right} < 0 || #{right} > 61"
          give_up_if "__builtin_mul_overflow(#{left}, INT64_C(1) << #{right}, &#{result})"

          [:int, result]
        when :>>
          give_up_if "#{right} < 0 || #{right} > 63"

          temp(:int, "#{left} >> #{right}")
        else skip "`#{name}` of two integers"
        end
      end

      def divide(function, left, right)
        give_up_if "#{right} == 0 || #{right} == -1"

        temp(:int, "#{function}(#{left}, #{right})")
      end

      def floats(name, left, right, types)
        case name
        when :+, :-, :*, :/ then temp(:float, "#{left} #{name} #{right}")
        when :fdiv then temp(:float, "#{left} / #{right}")
        when :%, :modulo
          # A ZeroDivisionError, as Ruby 4.1 gives for floats too
          give_up_if "#{right} == 0"

          temp(:float, "rb2c_fmod(#{left}, #{right})")
        when :**
          # A negative number with a part of a power gives a Complex
          give_up_if "#{left} < 0 && #{right} != round(#{right})"

          return temp(:float, "rb2c_int_pow(#{left}, #{right})") if types == [:int, :float]

          square = types == [:float, :int]
          temp(:float,
               square ? "(#{right} == 2.0 ? #{left} * #{left} : pow(#{left}, #{right}))" : "pow(#{left}, #{right})")
        else skip "`#{name}` of floats"
        end
      end

      # Past 2**53 a double cannot hold every integer, so Ruby decides.
      def as_float(type, value)
        return value if type == :float

        give_up_if "#{value} > RB2C_EXACT || #{value} < -RB2C_EXACT"
        temp(:float, "(double)#{value}").last
      end

      def compare(name, left, right)
        types = [left.first, right.first]
        same = types.uniq.size == 1 && [:int, :float].include?(types.first)
        same ||= types == [:bool, :bool] && [:==, :!=].include?(name)
        return temp(:bool, "#{left.last} #{name} #{right.last}") if same

        skip "`#{name}` of #{types.join(' and ')}" unless types.all? { [:int, :float].include?(it) }

        temp(:bool, "#{as_float(*left)} #{name} #{as_float(*right)}")
      end

      def unary(name, (type, value))
        return [:bool, (type == :nil).to_s] if name == :nil? && type != :any
        return temp(:bool, "#{value} #{TESTS[name]}") if TESTS.key?(name) && [:int, :float].include?(type)
        return list_call(name, type, value) if list?(type)

        case [type, name]
        in [:int | :float, :+@] then [type, value]
        in [:int, :-@] then integers(:-, 'INT64_C(0)', value)
        in [:float, :-@] then temp(:float, "-(#{value})")
        in [:int, :~] then temp(:int, "~#{value}")
        in [:int, :even?] then temp(:bool, "(#{value} & 1) == 0")
        in [:int, :odd?] then temp(:bool, "(#{value} & 1) != 0")
        in [:int, :succ | :next] then integers(:+, value, 'INT64_C(1)')
        in [:int, :pred] then integers(:-, value, 'INT64_C(1)')
        in [:int, :abs | :magnitude]
          give_up_if "#{value} == INT64_MIN"
          temp(:int, "#{value} < 0 ? -(#{value}) : #{value}")
        in [:float, :abs | :magnitude] then temp(:float, "fabs(#{value})")
        in [:int, :to_i | :floor | :ceil | :round | :truncate | :to_int] then [type, value]
        in [:float, :to_f] then [type, value]
        in [:int, :to_f] then [:float, as_float(type, value)]
        in [:float, :to_i | :truncate | :to_int] then to_int("trunc(#{value})")
        in [:float, :floor | :ceil | :round] then to_int("#{name}(#{value})")
        in [:float, :nan?] then temp(:bool, "isnan(#{value})")
        in [:float, :finite?] then temp(:bool, "isfinite(#{value})")
        else skip "calls `#{name}`"
        end
      end

      # number.round(3)
      def round((type, value), (_, digits))
        give_up_if "#{digits} < 1 || #{digits} > 14"

        type == :int ? [type, value] : temp(:float, "rb2c_round(#{value}, (int)#{digits})")
      end

      # NaN fails the test too.
      def to_int(value)
        _, number = temp(:float, value)
        give_up_if "!(fabs(#{number}) < 4e18)"

        temp(:int, "(int64_t)#{number}")
      end

      def math(node, list)
        skip "calls `#{node.receiver.name}.#{node.name}`" unless list.size == 1

        arg = expr(list.first)
        skip 'Math of an object' unless [:int, :float].include?(arg.first)
        return isqrt(*arg) if node.receiver.name == :Integer && node.name == :sqrt

        skip "calls `#{node.receiver.name}.#{node.name}`" if node.receiver.name == :Integer
        value = as_float(*arg)

        case node.name
        when :sqrt
          give_up_if "#{value} < 0"

          temp(:float, "#{value} == 0 ? 0.0 : sqrt(#{value})")
        when :log
          give_up_if "!(#{value} > 0)"

          temp(:float, "log(#{value})")
        when *MATH then temp(:float, "#{node.name}(#{value})")
        else skip "calls `Math.#{node.name}`"
        end
      end

      def isqrt(type, value)
        skip 'Integer.sqrt of a float' unless type == :int

        give_up_if "#{value} < 0 || #{value} > RB2C_EXACT"
        temp(:int, "rb2c_isqrt(#{value})")
      end

      def at((list_type, list), (type, index))
        skip 'a list with an index that is not an integer' unless type == :int

        _, place = temp(:int, "#{index} < 0 ? #{index} + #{length(list_type, list)} : #{index}")

        # As a number without a sign, one below 0 is a very large one
        give_up_if "(uint64_t)#{place} >= (uint64_t)#{length(list_type, list)}"

        item(list_type, list, place)
      end
    end
  end
end

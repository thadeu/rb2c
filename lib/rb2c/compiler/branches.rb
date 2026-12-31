# frozen_string_literal: true

module RB2C
  class Compiler
    # `if`, `case`, and the tests whose answer is known from the types: then only one side is compiled.
    module Branches
      KNOWN = { 'true' => true, 'false' => false }.freeze

      private

      def branch(node)
        yes, no = sides(node)

        fork(condition(node.predicate), -> { statement(yes) }, -> { statement(no) })
      end

      def fork(test, yes, no)
        return (KNOWN[test] ? yes : no).call if KNOWN.key?(test)

        ends = [yes, no].map { |side| block(&side) }
        open_if(test, ends)

        :never if ends.all? { |_, type, _| type == :never }
      end

      def sides(node)
        other = node.is_a?(Prism::IfNode) ? node.subsequent : node.else_clause
        other = other.statements if other.is_a?(Prism::ElseNode)

        node.is_a?(Prism::IfNode) ? [node.statements, other] : [other, node.statements]
      end

      # The lines of a side, its result, and what it assigned.
      def block(&)
        before = @assigned.dup
        lines, result = capture(&)

        [lines, result, @assigned]
      ensure
        @assigned = before
      end

      def open_if(test, ends)
        emit "if (#{test}) {"
        @lines.concat(ends[0][0])
        emit '} else {'
        @lines.concat(ends[1][0])
        emit '}'

        # After the `if`, a variable has a value when each side that goes on gave it one
        after = ends.reject { |_, result, _| Array(result).first == :never }.map(&:last)
        @assigned |= after.reduce(:&) if after.any?
      end

      def if_value(node)
        yes, no = sides(node).map { |side| -> { side.is_a?(Prism::IfNode) ? expr(side) : body(side) } }

        choice(condition(node.predicate), yes, no)
      end

      def choice(test, yes, no)
        return (KNOWN[test] ? yes : no).call if KNOWN.key?(test)

        ends = [yes, no].map { |side| block { usable(side.call) } }
        types = ends.map { |_, (type, _), _| type } - [:never]
        return open_if(test, ends) && [:never, nil] if types.empty?

        type = types.uniq.size == 1 ? types.first : tail_type(types)
        name = fresh('t')
        hold(type, name)

        ends.each do |lines, (side, value), _|
          lines << "#{name} = #{type == :any ? format(BOX[side], value) : value};" unless side == :never
        end
        open_if(test, ends)

        [type, name]
      end

      def usable(value)
        skip 'uses a text' if @literals.include?(value.last)

        value
      end

      # An `if` that gives two types can only be returned.
      def tail_type(types)
        skip 'an `if` gives two types' unless types.all? { BOX.key?(it) }

        :any
      end

      def case_node(node, value)
        skip 'case without a value' unless node.predicate

        subject = expr(node.predicate)
        other = node.else_clause&.statements

        if value
          pick(subject, node.conditions, other, :choice,
               :body)
        else
          pick(subject, node.conditions, other, :fork, :statement)
        end
      end

      def pick(subject, conditions, other, way, how)
        return send(how, other) if conditions.empty?

        first, *rest = conditions
        test = first.conditions.map { |one| match(subject, one) }.reduce { |left, right| either(left, right) }

        send(way, test, -> { send(how, first.statements) }, -> { pick(subject, rest, other, way, how) })
      end

      def either(left, right)
        return 'true' if [left, right].include?('true')

        ([left, right] - ['false']).then { |list| list.empty? ? 'false' : temp(:bool, list.join(' || ')).last }
      end

      # What `one === subject` says.
      def match(subject, one)
        return within(subject, one) if one.is_a?(Prism::RangeNode)

        type, value = expr(one)
        types = [subject.first, type]
        return (types.uniq.size == 1).to_s if types.include?(:nil) && !types.include?(:any)
        return string_call(:==, subject, [[type, value]]).last if types == [:str, :str]

        skip "`when` of #{types.join(' and ')}" unless (types - [:int, :float, :bool]).empty?
        return 'false' if types.uniq.size > 1 && types.include?(:bool)

        compare(:==, subject, [type, value]).last
      end

      def within(subject, range)
        return 'false' if subject.first == :nil

        skip '`when` with a range without an end' unless range.left && range.right
        from, to = [range.left, range.right].map { expr(it) }
        skip '`when` with another range' unless [subject, from, to].all? { [:int, :float].include?(it.first) }

        tests = [compare(:>=, subject, from), compare(range.exclude_end? ? :< : :<=, subject, to)]
        temp(:bool, tests.map(&:last).join(' && ')).last
      end

      # A C test, true when Ruby takes the node as true.
      def condition(node)
        case node
        when Prism::ParenthesesNode
          nodes = node.body.is_a?(Prism::StatementsNode) ? node.body.body : [node.body]

          nodes.size == 1 ? condition(nodes.first) : truth(*expr(node))
        when Prism::AndNode then short(node, true)
        when Prism::OrNode then short(node, false)
        when Prism::CallNode
          node.name == :! && node.receiver ? opposite(condition(node.receiver)) : truth(*expr(node))
        else truth(*expr(node))
        end
      end

      def opposite(test) = KNOWN.key?(test) ? (!KNOWN[test]).to_s : temp(:bool, "!#{test}").last

      def truth(type, value)
        case type
        when :bool then value
        when :int, :float, :str, *Lists::ITEMS.keys then 'true'
        when :nil then 'false'
        when :any then "RTEST(#{value})"
        else skip 'a condition with an unknown type'
        end
      end

      def short(node, wanted)
        left = condition(node.left)
        return KNOWN[left] == wanted ? condition(node.right) : left if KNOWN.key?(left)

        _, name = temp(:bool, left)
        emit "if (#{'!' unless wanted}#{name}) {"
        maybe { emit "#{name} = #{condition(node.right)};" }
        emit '}'

        name
      end
    end
  end
end

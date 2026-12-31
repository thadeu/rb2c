# frozen_string_literal: true

module RB2C
  class Compiler
    # What a part of Ruby is called by the people who write it, and not by Prism.
    module Words
      NAMES = {
        'Begin' => 'rescue or ensure', 'RescueModifier' => 'rescue', 'Super' => 'super', 'ForwardingSuper' => 'super',
        'Yield' => 'yield', 'Lambda' => 'a lambda', 'Defined' => 'defined?', 'Self' => 'self',
        'Splat' => 'a splat, `*list`',
        'String' => 'a text', 'InterpolatedString' => 'a text with a value inside', 'XString' => 'a shell command',
        'Symbol' => 'a symbol', 'InterpolatedSymbol' => 'a symbol', 'Hash' => 'a hash', 'KeywordHash' => 'a hash',
        'Range' => 'a range', 'RegularExpression' => 'a regular expression',
        'InterpolatedRegularExpression' => 'a regular expression', 'MatchWrite' => 'a regular expression',
        'MultiWrite' => 'many values at once, `a, b = list`',
      }.freeze

      CHANGES = { 'InstanceVariable' => 'an @variable', 'ClassVariable' => 'a @@variable',
                  'GlobalVariable' => 'a $variable', 'Constant' => 'a constant',
                  'Index' => 'an item with `||=` or `+=`', 'Call' => 'another object', }.freeze

      CHANGE = /\A(#{CHANGES.keys.join('|')})(.*)\z/

      # The reason for a node that C cannot be: "uses a hash", "changes an @variable".
      def self.reason(node)
        name = node.class.name[/\w+$/].delete_suffix('Node')
        what, change = name.match(CHANGE)&.captures

        return "uses #{NAMES.fetch(name, name)}" unless what

        change.end_with?('Write') ? "changes #{CHANGES[what]}" : "reads #{CHANGES[what]}"
      end
    end
  end
end

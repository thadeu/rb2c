# frozen_string_literal: true

require_relative 'arguments'

VALUES = [0, 1, 4, 2.5, -3, nil, 'text', [1, 2, 3], [0.5, 1.5], [], [1, nil], true, false, :a, { step: 2 }].freeze

def answer(who, name, *, **)
  value = who.send(name, *, **)

  value.is_a?(Float) ? [value].pack('G').unpack1('H*') : value.inspect
rescue StandardError, SystemStackError => e
  "#{e.class}: #{e.message}"
end

one = Arguments.new
methods = Arguments.instance_methods(false) + Arguments.private_instance_methods(false)

methods.grep_v(/rb2c/).sort.each do |name|
  method = one.method(name)
  puts "#{name} #{method.arity} #{method.parameters.map(&:first)} #{Arguments.private_method_defined?(name)}"

  puts "#{name}() #{answer(one, name)}"
  VALUES.each { |a| puts "#{name}(#{a.inspect}) #{answer(one, name, a)}" }

  VALUES.product(VALUES) do |a, b|
    puts "#{name}(#{a.inspect}, #{b.inspect}) #{answer(one, name, a, b)}"
    puts "#{name}(#{a.inspect}, 2, #{b.inspect}) #{answer(one, name, a, 2, b)}"

    [:step, :strict, :limit, :from, :by, :if, :other].each do |key|
      puts "#{name}(#{a.inspect}, #{key}: #{b.inspect}) #{answer(one, name, a, key => b)}"
    end
  end
end

# With the names too, when a line of Ruby stays there
[:optional, :keyword, :after, :rest, :ignores_named].each { |name| p one.method(name).parameters }

# Too large for the C
p one.optional(5, 2**62), one.keyword(5, step: 2**62), one.rest(2**62, 2**62), one.rest(2**70)

p one.required(4, step: 2, start: 5), one.with_reduce(4, step: 2, start: 5), one.seven(1, 2, 3), one.seven(1.5, 2, 3, 4)
p one.seven(1, 2, 3, 4, e: 5, f: 6, g: 7), one.fourteen(*1..14), one.sixteen(*1..16), one.reserved(3, if: 4, class: 5)

[+'abc', +"\xFF".b, 'frozen'].each do |text|
  puts answer(one, :in_place, text), text.bytes.inspect
  puts answer(one, :in_place, text, by: 3), text.bytes.inspect
end

p Functions.first(5), Functions.first(5, 2), Functions.second(5)
p answer(one, :hidden, 4), (one.hidden(4) rescue $!.message), (one.guarded(4) rescue $!.message)
p Arguments.send(:secret, 5), (Arguments.secret(5) rescue $!.message)

[true, false, nil, 0, 'yes'].each { |on| p Switch.new(on).total(5), Switch.new(on).through(5) }
[[1, 2, 3], [0.5, 1.5, 2.5], [1], nil].each { |list| puts answer(Table.new(list), :total, 3) }

p Ractor.new { Arguments.new.keyword(10, step: 3) + Arguments.new.optional(10) }.value

# frozen_string_literal: true

STRANGE = Class.new(String)
WITH_VARIABLE = 'with a variable'.b.tap { it.instance_variable_set(:@a, 1) }
STRINGS = ['', 'a', '0', '123', 'ação é', "\xff\x00\x80abc".b, "\xff\xfe", 'x' * 700, "one two\n three", 'olá'.encode('UTF-16LE'),
           'olá'.encode('ISO-8859-1'), 'plain'.encode('US-ASCII'), STRANGE.new('mine'), WITH_VARIABLE, nil, 5, :sym, [1, 2],].freeze
PLACES = [0, 1, 2, 5, -1, -2, 61, 62, 255, 256, 1000, 2**40, 2**62, 2**70, 1.0, nil, '1'].freeze

# The value, and how each argument is after the call: a string that Ruby finds half changed is the worst bug.
def text_show(value)
  case value
  when String then "#{value.class} #{value.encoding} #{value.valid_encoding?} #{value.ascii_only?} #{value.frozen?} #{value.bytesize} #{value.unpack1('H*')[0, 1500]}"
  when Array then value.map { text_show(it) }.inspect
  else show(value)
  end
end

def text_call(name, args)
  mine = args.map { it.is_a?(String) ? it.dup : it }
  result = begin
    text_show(Texts.public_send(name, *mine))
  rescue StandardError => e
    "#{e.class}: #{e.message}"
  end

  puts "#{name}#{args.inspect[0, 200]} => #{result} after #{text_show(mine)}"
end

{ [:byte_sum, :hash, :words, :checksum, :named, :unpack, :unpack_long, :unpack_short, :bytes, :chars, :turned, :histogram, :spread,
    :constant_time_sum,] => [STRINGS],
  [:at_byte, :shift, :until_zero, :fill, :fill_twice] => [STRINGS, PLACES - [2**40]],
  # Not 2**62: Ruby would ask the system for that memory, and an emulator stops there
  [:repeated] => [STRINGS, PLACES - [2**40, 2**62]],
  [:char, :weight, :rate, :late, :base62, :letters, :kind, :missing, :pack, :pack_long, :pack_signed, :helped, :minus] => [PLACES + [3, 9, 10, 12_345, -300, -2**62, 2**33]],
  [:mask, :masked, :swap_bytes, :same_text, :joined, :secure_compare] => [STRINGS, STRINGS + ['abcd', 'é' * 4]],
  [:set] => [STRINGS, PLACES, PLACES], [:cut] => [STRINGS, PLACES, PLACES], [:unused] => [PLACES, [nil, 1, 'a', {}]],
  [:little, :little_float] => [[*PLACES, -0.0, 0.0, Float::NAN, 2.5, -7], [*PLACES, -0.0, Float::INFINITY, Float::NAN, -7]],
  [:pixels, :halves, :picked] => [[[], [1, 2, 3], [1, 2], [200, 100, 50, 7, 8, 9], [1.5, 2.5, 3.5], [1, nil, 2], [2**62, 2**62, 1], nil, 'abc']],
  [:slices] => [[[], [1, 2, 3, 4], [1, 2, 3], [1.5, 2.5], [1, 2, nil, 4]], [1, 2, 3, 4, 0, 2**62, nil]],
  [:average] => [['x' * 40, "\x01\x02\xf0".b * 10, nil], [0, 5, -3, nil], [nil, 0, 1, false, 1.0], [0, 3, 12, 30, 100, nil]], }.each do |names, lists|
  names.each { |name| lists.first.product(*lists.drop(1)).each { |args| text_call(name, args) } }
end

puts(try { Texts.repeated('ab', 2**62) })

# Frozen, shared with another one, one string twice, and long enough for the notes to become a copy.
frozen = 'frozen text'.b.freeze
puts(try { Texts.shift(frozen, 1) }, frozen, try { Texts.set(frozen, 99, 1) }, try { Texts.average(frozen, 0, nil, 3) })
long = 'y'.b * 5_000
part = long.byteslice(1_000, 3_000)
copy = long.dup
puts Texts.shift(part, 1), long == copy, part[0, 5], try { Texts.until_zero(long, 5_001) }, long == copy, long.getbyte(9)
puts Texts.swap_bytes(copy, copy), copy == long, try { Texts.swap_bytes(copy, 'short'.b) }, copy[0, 9]
zero = ('1' * 3_000) + '0' + ('1' * 9)
puts try { Texts.until_zero(zero, 3_005) }, zero.sum, try { Texts.swap_bytes('q'.b * 4_000, zero) }, zero.sum
puts Texts.bytes('abc').frozen?, Texts.late(1), Texts::LATE.push(9).size, Texts.late(3), Texts::Helper.twice(4), Texts::Helper.twice(2.5)
puts Class.new { include Texts::Helper }.new.send(:twice, 3), Class.new { include Texts::Color }.new.pick(3)
puts Ractor.new { [Texts.base62(10**15), Texts.checksum('abc'), Texts.late(0)] rescue "#{$!.class}: #{$!.message}" }.value.inspect
puts Array.new(3) { Ractor.new { Array.new(200) { Texts.mask('payload', 'abcd') }.uniq } }.map(&:value).inspect

inner = [:limit, :outer, :twice, :loop_value, :outside, :wbits, :early, :maybe]
[Texts::Names::Inner, Texts::Names::Child].each { |type| puts inner.map { |name| try { type.new.public_send(name, 3) } }.inspect }
puts Texts::Names::Child.new.inherited(3), Texts::Names.hidden(3)

GC.stress = true
puts [Texts.base62(2**60), Texts.mask('some text', 'keys'), try { Texts.until_zero('1' * 100, 101) }, Texts.pixels([1, 2, 3, 4, 5, 6]), Texts.histogram('abcABC')].inspect
GC.stress = false

random = Random.new(3)
puts Array.new(2_000) { Texts.base62(random.rand(2**62)) }, Array.new(300) { Texts.checksum(random.bytes(random.rand(300))) }

# frozen_string_literal: true

# Every way to write the arguments of a method. Ruby reads them, and the C does the work.
class Arguments
  STEP = 2

  def optional(n, step = 1) = n.times.sum { |i| i * step }
  def reads_others(n, last = n * 2, step = last - n) = n.upto(last).sum { |i| i * step }
  def constant(n, step = STEP) = n.times.sum { |i| i * step }
  def from_ruby(n, step = rand(1..1)) = n.times.sum { |i| i * step }
  def keyword(n, step: 1) = n.times.sum { |i| i * step }
  def required(n, step:, start: 0) = n.times.sum(start) { |i| i * step }
  def with_reduce(n, step:, start: 0) = n.times.reduce(start) { |sum, i| sum + (i * step) }
  def after(first, middle = 5, last) = first.upto(last).sum { |i| i * middle }
  def pairs((a, b), n) = n.times.sum { |i| (i * a) + b }
  def two(_, _) = 3.times.sum { |i| i + _ }
  def reserved(n, if: 1, class: 2) = n.times.sum { |i| i }

  def rest(*list)
    total = 0
    list.each { |x| total += x * 2 }
    total
  end

  def rest_after(start, *list, last) = list.sum { |x| (x * start) + last }
  def ignores(n, *, **, &) = n.times.sum { |i| i }
  def ignores_named(n, *_rest, **_options, &_block) = n.times.sum { |i| i }
  def nothing_else(n, **nil) = n.times.sum { |i| i }

  def flag(list, strict: false)
    total = 0
    list.each { |x| total += strict && x < 0 ? 0 : x }
    total
  end

  def limit(list, limit: nil)
    limit ||= list.size
    total = 0
    limit.times { |i| total += list[i] }
    total
  end

  def maybe(list, limit = nil)
    limit = 2 if limit.nil?
    total = 0
    list.each { |x| total += x if x > limit }
    total
  end

  def in_a_loop(n, start = nil)
    total = 0

    n.times do |i|
      start ||= i + 5
      total += start
    end

    total
  end

  def text(text = 'abc', from: 0) = text.each_byte.sum { |byte| byte + from }

  def without_parentheses n, step = 3
    n.times.sum { |i| i * step }
  end

  def in_place(text, by: 1)
    text.bytesize.times { |i| text.setbyte(i, text.getbyte(i) + by) }
    text.bytesize / (by - 3)
  end

  def seven(a, b, c, d = 1, e: 2, f: 0.5, g: 3) = 3.times.sum { |i| (i * a) + b + c + d + e + f + g }
  def fourteen(a, b, c, d, e, f, g, h, i, j, k, l, m, n) = 2.times.sum { |z| z + a + n }
  def sixteen(a, b, c, d, e, f, g, h, i, j, k, l, m, n, o, _p) = 2.times.sum { |z| z + a + o }

  # From C to C, where no Ruby reads the arguments
  def calls(n)
    n.times.sum do |i|
      optional(i) + optional(i, 3) + reads_others(i) + reads_others(i, i + 3) + keyword(i) + keyword(i, step: i) +
        with_reduce(i, start: 2, step: 3) + small(i, on: i > 2) + small(i)
    end
  end

  def calls_short(n) = n.times.sum { |step| keyword(3, step:) }
  def calls_text(text) = 3.times.sum { |i| byte(text) + byte(text, at: i) + byte(text, i) }
  def calls_wrong(n) = n.times.sum { |i| small(i, 2, 3) }
  def calls_missing(n) = n.times.sum { |i| with_reduce(i) }
  def calls_limit(list) = 3.times.sum { |i| limit(list) + limit(list, limit: i) }

  def small(i, add = i + 1, on: false) = on ? i + add : i
  def byte(text, more = 0, at: -1) = text.getbyte(at) + more

  private def hidden(n) = n.times.sum { |i| i }
  protected def guarded(n, step = 1) = n.times.sum { |i| i * step }
  private_class_method def self.secret(n) = n.times.sum { |i| i }

  def already(n) = n.times.sum { |i| i }
  def already(n) = n.times.sum { |i| i + 1000 } unless method_defined?(:already)

  def again(n, step = 1)
    n.times.sum { |i| i * step }
  end unless method_defined?(:again)
end

module Functions
  def first(n, step = 1) = n.times.sum { |i| i * step }
  def second(n) = n.times.sum { |i| i }
  module_function :first, :second
end

class Switch
  def initialize(on) = @on = on

  def total(n) = n.times.sum { |i| @on ? i : 1 }
  def through(n) = n.times.sum { |i| one(i) }
  def one(i) = @on ? i : 1
end

class Table
  def initialize(list) = @list = list

  def total(n) = n.times.sum { |i| item(i) }
  def item(i) = @list[i]
end

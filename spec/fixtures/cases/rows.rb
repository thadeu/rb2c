# Lists of lists, and the lists that the C makes.
module Rows
  KERNEL = [[1, 2, 1].freeze, [2, 4, 2].freeze].freeze
  CURVES = [[0.5, 1.5], [2.5]].freeze

  def self.multiply(a, b)
    a.map { |row| (0...b.first.size).map { |j| (0...b.size).sum { |k| row[k] * b[k][j] } } }
  end

  def self.trace(a) = a.size.times.sum { |i| a[i][i] }
  def self.corner(a, i, k) = a.size.times.sum { a[i][k] }
  def self.widths(a) = a.map { |row| row.size }
  def self.sums(a) = a.map { |row| row.sum }
  def self.longest(a) = a.map { |row| row.max }.max
  def self.same_row(a, i) = (a.each { |row| row.size }; a[i])
  def self.itself(a) = a.each { |row| row.sum { |x| x } }
  def self.row(list) = list.sum { |x| x * 2 }
  def self.by_row(a) = a.size.times.sum { |i| row(a[i]) }
  def self.weights(n) = n.times.sum { |i| KERNEL[i % 2][i % 3] } + CURVES[1][0]
  def self.copy(list) = list.dup.tap { |other| other[0] = other[0] + other[0] }
  def self.scaled(a, by) = a.map { |row| row.map { |x| x * by } }

  # One row in many places
  def self.shared(n)
    row = Array.new(3, 0)
    rows = Array.new(n, row)
    n.times { |i| rows[i][i % 3] += i }
    rows << [7] << row
    rows
  end

  def self.moved(n)
    rows = [[1.5], [2.5]]
    first = rows[0]
    n.times { |i| rows[0] = [i * 0.5]; first << i * 1.0 }
    rows[1] = first
    first << 9.5
    rows
  end

  def self.buckets(list, n)
    out = Array.new(n) { [] }
    list.each { |x| out[x.to_i % n] << x }
    out
  end

  def self.triangle(n)
    rows = []
    n.times do |i|
      row = []
      (i + 1).times { |k| row << (k.zero? || k == i ? 1 : rows[i - 1][k - 1] + rows[i - 1][k]) }
      rows << row
    end
    rows
  end

  def self.nothing(n)
    return [] if n < 3

    n.times.map { |i| i * 0.5 }
  end

  def self.sieve(n)
    prime = Array.new(n + 1, true)
    prime[0] = prime[1] = false
    2.upto(Integer.sqrt(n)) { |i| (i * i).upto(n) { |k| prime[k] = false if (k % i).zero? } if prime[i] }
    prime
  end

  def self.fill(rows, value) = rows.each { |row| row.size.times { |k| row[k] = value } }
  def self.filled(n) = fill(Array.new(n) { Array.new(2, 0) }, n)
  def self.flags(n) = Array.new(n) { |i| Array.new(2) { |k| i > k } }
  def self.packed(n) = Array.new(n) { |i| i * 40 }.pack('n*')
  def self.slices(n) = Array.new(n) { |i| i }.each_slice(3).map { |part| part.sum * part.size }
  def self.ends(n) = Array.new(n) { |i| [i, i * i] }.last
  def self.large(n) = Array.new(n) { |i| i << 40 }

  # Each loop inside is short, and all together never end
  def self.short(n)
    rows = [[1.0]]
    loop { 3.times { |i| rows[0][0] += [i, i + 1].max * 0.5 }; break if n > 5 }
    rows
  end

  def self.search(n)
    count = 0
    loop { count += 1 if (0..900).any? { |i| i == 800 }; break if count > n }
    count
  end

  def self.watch(a)
    seen = 0
    seen += 1 while a[0][0] < 5
    seen > 0
  end
end

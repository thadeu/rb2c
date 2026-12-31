require_relative 'rows'

GRIDS = [[], [[]], [[], [1]], [[1]], [[1, 2], [3, 4]], [[1, 2, 3], [4, 5]], [[1.0, 2.0], [3.0, 4.0]], [[0.1] * 10] * 10, [[1, 2.5], [3, 4]], [[1], [2.5]],
         [[1], nil], [[1], 2], [1, 2], [[2**62, 2**62], [1, 1]], [[2**70]], [[Float::NAN, 1.0]], [[nil]], [[:a]], [[[1]]], [Class.new(Array).new([1, 2])],
         [[1], []], nil, 3, 'abc', { a: 1 }].freeze

def rows(name, *args)
  before = args.inspect
  result = try { Rows.public_send(name, *args) }

  puts "#{name}#{before} => #{result}#{' and changes it' if before != args.inspect}"
end

[:trace, :widths, :sums, :longest, :itself, :by_row].each { |name| GRIDS.each { rows(name, it) } }
GRIDS.product(GRIDS) { |a, b| rows(:multiply, a, b) }
GRIDS.product([0, 1, -1, -3, 9, nil, 1.0], [0, 1, -2]) { |a, i, k| rows(:corner, a, i, k); rows(:same_row, a, i) if k.zero? }
GRIDS.product([2, 0.5, nil, 2**62]) { rows(:scaled, *it) }
ITEMS.each { rows(:copy, it) }
ITEMS.product([1, 3, 0, -1, 2.5]) { rows(:buckets, *it) }
[:weights, :shared, :moved, :triangle, :nothing, :sieve, :filled, :flags, :packed, :slices, :ends, :large].each { |name| SMALL.each { rows(name, it) } }

grid = [[1, 2], [3]]
puts Rows.itself(grid).equal?(grid), Rows.same_row(grid, 1).equal?(grid[1])

many = Rows.shared(4)
puts many.map { |row| many.index { it.equal?(row) } }.inspect
many[0] << 5
puts many.inspect, Rows.moved(2).then { |all| all[0] << 1.0; all }.inspect

work = -> { [Rows.triangle(12), Rows.shared(5), Rows.moved(20), Rows.buckets([1.5, 2.5, 3.5] * 9, 2), Rows.scaled([[1, 2], [3]], 2), Rows.sieve(40)] }
calm = work.call
GC.stress = true
puts work.call == calm
GC.stress = false
puts Array.new(3) { Thread.new { Array.new(200) { work.call == calm }.all? } }.map(&:value).inspect
puts Ractor.new { Rows.shared(4) + Rows.triangle(9) }.value.inspect

[-> { Rows.short(1) }, -> { Rows.search(10**15) }].each do |endless|
  start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  puts(try { Timeout.timeout(0.2, &endless) })
  puts Process.clock_gettime(Process::CLOCK_MONOTONIC) - start < 1
end

watched = [[1]]
watcher = Thread.new { Rows.watch(watched) }
Thread.pass until watcher.status == 'run' || watcher.stop?
watched[0][0] = 9
puts watcher.join(10) ? 'it saw the new item' : 'it never saw it'

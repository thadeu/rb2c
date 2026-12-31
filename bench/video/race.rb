# frozen_string_literal: true

# Each row is one CPU, and each ball is one request that it calculates. With 4 CPUs, each one needs
# 4 / (requests per second) for a request, so the speed of a ball is what was measured. Only the start of each row is
# chosen: the four rows of a server do not leave at the same time.
class Race
  include Shapes

  # A second of the video is a millisecond of the servers
  RUN = 10.0
  START = 0.8
  LENGTH = START + RUN + 0.7

  TRACK = (270..800)
  PILE = 842
  TOP = 176
  LANE = 122
  ROW = 21

  # When each server gets its color
  SLOW = 4.0
  FAST = 6.0

  def draw(time)
    now = (time - START).clamp(0.0, RUN)

    [
      title('Now run it. Same calculation, 4 CPUs.', [EDGE, 72]),
      note('Each ball is one request.', [EDGE, 106]),
      text(format('%.1f ms', now), [WIDTH - EDGE, 72], size: 38, bold: true, from: 'end'),
      note('1000 times slower than real', [WIDTH - EDGE, 106], from: 'end'),
      *Numbers::SERVERS.each_with_index.map { |server, place| lane(server, TOP + (place * LANE), now) },
    ].join
  end

  private

  def lane(server, top, now)
    color = paint(server, now)
    middle = top + (ROW * 1.5)
    done = places(server, now).sum(&:floor)

    [
      text(server.name, [EDGE, middle], size: 24, bold: true, color: color == GREY ? INK : color),
      note(server.how, [EDGE, middle + 25]),
      track(server, top, now, color),
      pile(done, top, color),
      text(done, [WIDTH - EDGE, middle + 14], size: 42, bold: true, from: 'end', color: color == GREY ? INK : color),
    ].join
  end

  def paint(server, now)
    from = { Numbers::BEFORE => SLOW, Numbers::AFTER => FAST }[server]

    from && now >= from ? server.color : GREY
  end

  # Where each CPU is in its work: 2.25 is two answers, and a quarter of the next one.
  def places(server, now)
    length = Numbers::CPUS * 1000.0 / server.rate

    Array.new(Numbers::CPUS) { |cpu| (now / length) + cpu.fdiv(Numbers::CPUS) }
  end

  def track(server, top, now, color)
    places(server, now).each_with_index.map do |place, cpu|
      down = top + (cpu * ROW)

      line([[TRACK.begin, down], [TRACK.end, down]], FAINT) +
        ball([TRACK.begin + (place.modulo(1) * TRACK.size), down], 8, color)
    end.join
  end

  # The answers, in columns of four.
  def pile(done, top, color)
    Array.new(done) { |one| ball([PILE + ((one / 4) * 18), top + ((one % 4) * ROW)], 7, color) }.join
  end
end

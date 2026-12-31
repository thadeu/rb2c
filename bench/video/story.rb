# frozen_string_literal: true

# Why it is hard: the question, the calculation, and what it does to a fast server.
module Story
  # The first seconds.
  class Question
    include Shapes

    LENGTH = 3.5

    def draw(time)
      work = (Numbers::WORK / 1e6).round(1)

      [
        show(grow(time, 0.2), text('One request.', [EDGE, 300], size: 64, bold: true)),
        show(grow(time, 1.1), text("#{work} million calculations.", [EDGE, 384], size: 64, bold: true)),
        show(grow(time, 2.0), text('Can Ruby do that?', [EDGE, 452], size: 30, color: SOFT)),
      ].join
    end
  end

  # The code of bench/option/option.rb, and the years that it makes.
  class Calculation
    include Shapes

    LENGTH = 8.5
    FILE = File.expand_path('../option/option.rb', __dir__)
    CODE = File.read(FILE)[/^  def self\.paths.*?^  end$/m].lines(chomp: true).map { it.delete_prefix('  ') }.freeze

    WORDS = /\b(def|do|end)\b/
    LOOPS = { 'count.times do' => '100 years', 'DAYS.times do' => '252 days',
              '12.times do' => '12 random numbers', }.freeze

    CHART = { left: 712, right: 1216, top: 190, bottom: 520 }.freeze
    PRICES = (45.0..195.0)

    def draw(time)
      day = (((time - 1.2) / 4.8).clamp(0.0, 1.0) * Numbers::DAYS).round

      [
        title('What is a stock option worth?', [EDGE, 80]),
        note('Nobody knows the future. So each request simulates 100 possible years, day by day.', [EDGE, 116]),
        code(time),
        show(grow(time, 0.8), years(day, time), count(day)),
        legend(grow(time, 6.2)),
      ].join
    end

    private

    def code(time)
      CODE.each_with_index.map do |line, index|
        down = 186 + (index * 23)
        place = LOOPS.keys.index { line.include?(it) }

        text(line, [EDGE, down], size: 15, font: MONO, color: line.match?(WORDS) ? SOFT : INK) +
          (place ? mark(LOOPS.values[place], down, grow(time, 1.2 + (place * 0.9))) : '')
      end.join
    end

    def mark(words, down, level)
      show(level, bar([EDGE - 14, down - 17], 4, 23, BLUE),
           text(words, [600, down], size: 17, color: BLUE, bold: true, from: 'end'))
    end

    # Each line is one possible year of the price.
    def years(day, time)
      over = grow(time, 6.2)

      line([[CHART[:left], down(Option::STRIKE)], [CHART[:right], down(Option::STRIKE)]], SOFT, 1) +
        prices.map { |list| year(list, day, over) }.join
    end

    def year(list, day, over)
      paid = list.last > Option::STRIKE
      points = list.first(day + 1).each_with_index.map { |price, index| [across(index), down(price)] }

      show(paid ? 0.75 : 0.45 - (over * 0.25), line(points, paid && over.positive? ? BLUE : GREY, 1.2))
    end

    def count(day)
      done = Numbers::YEARS * day * Numbers::DRAWS

      text(commas(done), [CHART[:left], 592], size: 54, bold: true) +
        note('random numbers, for one request', [CHART[:left], 624]) +
        note('100 possible years of a price', [CHART[:left], 172])
    end

    def legend(level) = show(level, note('In blue, the years that pay', [CHART[:right], 172], from: 'end', color: BLUE))

    def across(day) = CHART[:left] + ((CHART[:right] - CHART[:left]) * day.fdiv(Numbers::DAYS))

    def down(price)
      CHART[:bottom] - ((CHART[:bottom] - CHART[:top]) * ((price - PRICES.begin) / (PRICES.end - PRICES.begin)))
    end

    # As Option.paths, but it keeps each day.
    def prices
      @prices ||= begin
        seed = 1

        Array.new(Numbers::YEARS) do
          price = Option::START

          [price] + Array.new(Numbers::DAYS) do
            noise = -6.0
            Numbers::DRAWS.times { noise += (seed = seed * 16_807 % 2_147_483_647) / 2_147_483_647.0 }

            price += price * (Option::DRIFT + (Option::RISK * noise))
          end
        end
      end
    end
  end

  # The same Rust server, without the calculation and with it.
  class Weight
    include Shapes

    LENGTH = 5.5
    WIDE = WIDTH - (EDGE * 2)

    def draw(time)
      [
        title('How heavy is it? Ask Rust.', [EDGE, 130]),
        row('A Rust server that only answers "ok"', Numbers::EMPTY, 240, grow(time, 0.5, 0.9)),
        show(grow(time, 2.0), row('The same server, with this calculation', Numbers::RUST.rate, 420, 1)),
        show(grow(time, 3.2), text('The server is not slow. The request is hard.', [EDGE, 620], size: 28)),
      ].join
    end

    private

    def row(name, rate, top, level)
      text(name, [EDGE, top], size: 22, color: SOFT) +
        bar([EDGE, top + 18], WIDE * rate.fdiv(Numbers::EMPTY) * level, 34, GREY) +
        text("#{commas((rate * level).round)} requests per second", [EDGE, top + 96], size: 32, bold: true)
    end
  end
end

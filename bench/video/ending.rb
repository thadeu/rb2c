# frozen_string_literal: true

# What to remember: the numbers, the command and the name.
module Ending
  # The bars, and then the wait.
  class Result
    include Shapes

    LENGTH = 7.5
    BARS = (270..860)
    TOP = 210
    LANE = 124
    WAIT = 3.4

    def draw(time)
      second = grow(time, WAIT, 0.4)

      [
        titles(second),
        note('requests per second', [BARS.begin, 160]),
        show(second, note('99% of the answers in', [WIDTH - EDGE, 160], from: 'end')),
        *Numbers::SERVERS.each_with_index.map { |server, place| row(server, TOP + (place * LANE), time, second) },
      ].join
    end

    private

    def titles(second)
      before = Numbers::BEFORE
      after = Numbers::AFTER
      rates = [before, after].map { commas(it.rate) }.join(' became ')

      show(1 - second, title("Same Ruby code. Same Puma. #{rates}.", [EDGE, 72])) +
        show(second, title("And the slowest 1%: from #{before.last} ms to #{after.last} ms.", [EDGE, 72]))
    end

    def row(server, middle, time, second)
      look = { size: 30, bold: true, color: server.color == GREY ? INK : server.color }

      [
        text(server.name, [EDGE, middle], **look, size: 24),
        note(server.how, [EDGE, middle + 25]),
        rate(server, middle, wide(server) * grow(time, 0.2, 0.9), look),
        show(second, text("#{server.last} ms", [WIDTH - EDGE, middle + 11], **look, from: 'end')),
      ].join
    end

    def rate(server, middle, wide, look)
      bar([BARS.begin, middle - 22], wide, 46, server.color) +
        text(commas(server.rate), [BARS.begin + wide + 16, middle + 11], **look)
    end

    def wide(server) = BARS.size * server.rate.fdiv(Numbers::SERVERS.map(&:rate).max)
  end

  # What a person has to do.
  class Command
    include Shapes

    LENGTH = 4.0
    WORDS = 'rb2c build .'

    def draw(time)
      typed = WORDS[0, ((time - 0.6) * 14).clamp(0, WORDS.size)]

      [
        title('No new language. No C to write.', [EDGE, 210]),
        text('$', [EDGE, 350], size: 52, font: MONO, color: SOFT),
        text(typed, [EDGE + 60, 350], size: 52, font: MONO, bold: true),
        show(grow(time, 1.9), text('The loops that calculate become C. The rest stays Ruby.', [EDGE, 450], size: 28)),
        show(grow(time, 2.4), text('And the app is one binary file, for Linux or for a Mac.', [EDGE, 494], size: 28)),
      ].join
    end
  end

  # The name, and where it is.
  class Logo
    include Shapes

    LENGTH = 4.5
    LINK = 'github.com/thadeu/rb2c'
    BOX = { at: [346, 224], tall: 172 }.freeze
    SMALL = 'Measured in Docker, Apple M5 Pro, arm64. It helps code that calculates, not a wait for a database.'

    def draw(time)
      [
        show(grow(time, 0.1), logo),
        show(grow(time, 0.8), middle('Your Ruby, with the speed of C.', 470, size: 30)),
        show(grow(time, 1.3), middle(LINK, 540, size: 26, color: SOFT, font: MONO),
             middle(SMALL, 676, size: 15, color: SOFT)),
      ].join
    end

    # The icon, a bit taller than the letters, and the name.
    def logo
      %(#{Box.draw(BOX[:at], BOX[:tall])}<text x="745" y="380" font-family="#{MONO}" ) +
        %(font-size="190" font-weight="700" text-anchor="middle" letter-spacing="-8"><tspan fill="#{RED}">rb</tspan>) +
        %(<tspan fill="#{BLUE}">2c</tspan></text>)
    end

    # Only the logo, for docs/assets/logo.svg
    def picture
      %(<svg xmlns="http://www.w3.org/2000/svg" width="634" height="180" viewBox="334 220 634 180">#{logo}</svg>)
    end

    private

    def middle(words, down, **) = text(words, [WIDTH / 2, down], from: 'middle', **)
  end
end

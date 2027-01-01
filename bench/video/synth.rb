# frozen_string_literal: true

# The instruments of music.rb, made from nothing: no sound here comes from a file.
class Synth
  RATE = 44_100
  TURN = Math::PI * 2

  # The echoes of a large room, in samples. They have no common divisor, so no tone stays.
  ROOM = [[1557, 1617, 1491, 1422], [1580, 1640, 1514, 1445]].freeze
  BACK = 0.84
  WET = 0.07

  # How a string sounds. `sway` is its vibrato, and `tail` is how long it takes to stop.
  LOOK = { side: 0.0, sway: 0.0, tail: 0.25 }.freeze

  def initialize(length)
    @size = (length * RATE).to_i
    @left = Array.new(@size, 0.0)
    @right = Array.new(@size, 0.0)
    @random = Random.new(1)
  end

  # Two saws that are not in tune, behind a filter: an orchestra from far away. It needs a level, an attack and a cut.
  def string(note, start, length, **look)
    look = LOOK.merge(look)

    [-0.0025, 0.0025].each do |off|
      saw(pitch(note) * (1 + off), start, length, **look, side: look[:side] + (off * 120))
    end
  end

  # A short note of a string.
  def pluck(note, start, level:, side:)
    step = pitch(note) / RATE
    phase = low = 0.0

    play(start, 0.24, side) do |time|
      phase = (phase + step) % 1.0
      low += (edge(phase, step) - low) * (0.05 + (0.3 * fade(time, 22)))

      low * level * fade(time, 13) * (time / 0.004).clamp(0.0, 1.0)
    end
  end

  # A large drum: its tone falls.
  def hit(start, level:)
    low = phase = 0.0

    play(start, 0.9) do |time|
      phase += (46 + (95 * fade(time, 26))) * TURN / RATE
      low += (noise - low) * 0.08
      skin = low * fade(time, 30)

      level * ((Math.sin(phase) * fade(time, 5.5)) + (skin * 0.9))
    end
  end

  def snare(start, level:)
    play(start, 0.3) do |time|
      level * ((noise * fade(time, 17)) + (Math.sin(TURN * 190 * time) * 0.5 * fade(time, 28)))
    end
  end

  def tick(start, level:)
    last = 0.0

    play(start, 0.06, 0.25) do |time|
      now = noise
      high = now - last
      last = now

      level * high * fade(time, 90)
    end
  end

  def crash(start, level:)
    last = 0.0

    play(start, 2.5) do |time|
      now = noise
      high = now - last
      last = now

      level * high * fade(time, 2.2)
    end
  end

  # Wind that gets louder and brighter, and then stops.
  def rise(start, length, level:)
    low = 0.0

    play(start, length) do |time|
      part = time / length
      low += (noise - low) * (0.01 + (0.35 * part * part))

      level * low * part * part * 2.5
    end
  end

  def bell(note, start, level:)
    tone = TURN * pitch(note)

    play(start, 1.8, 0.15) do |time|
      metal = 1.6 * fade(time, 6) * Math.sin(tone * 2.0 * time)

      level * Math.sin((tone * time) + metal) * fade(time, 3.2)
    end
  end

  # A WAV file, in stereo.
  def write(path)
    sides = [room(@left, ROOM[0]), room(@right, ROOM[1])]
    data = sides[0].zip(sides[1]).flatten.map { (Math.tanh(it * 1.1) * 32_000).round }.pack('s<*')

    File.binwrite(path, head(data.bytesize) + data)
  end

  private

  def head(size)
    ['RIFF', size + 36, 'WAVE', 'fmt ', 16, 1, 2, RATE, RATE * 4, 4, 16, 'data', size].pack('a4Va4a4VvvVVvva4V')
  end

  def fade(time, speed) = Math.exp(-time * speed)

  def pitch(note) = 440.0 * (2.0**((note - 69) / 12.0))

  def noise = (@random.rand * 2.0) - 1.0

  # A saw without the noise of its corner.
  def edge(phase, step)
    value = (2.0 * phase) - 1.0

    if phase < step
      part = phase / step
      value -= part + part - (part * part) - 1.0
    elsif phase > 1.0 - step
      part = (phase - 1.0) / step
      value -= (part * part) + part + part + 1.0
    end

    value
  end

  def saw(tone, start, length, **look)
    look => { level:, attack:, tail: }
    voice = soft(tone, look[:sway], 1.0 - Math.exp(-TURN * look[:cut] / RATE))

    play(start, length + tail, look[:side]) { |time| voice.call(time) * level * loud(time, attack, length, tail) }
  end

  # A saw that goes two times through a filter, and so loses its high tones.
  def soft(tone, sway, filter)
    phase = @random.rand
    first = second = 0.0

    lambda do |time|
      step = tone * (1.0 + (sway * Math.sin(TURN * 5.2 * time))) / RATE
      phase = (phase + step) % 1.0

      first += (edge(phase, step) - first) * filter
      second += (first - second) * filter
    end
  end

  def loud(time, attack, length, tail)
    return time / attack if time < attack

    time > length ? 1.0 - ((time - length) / tail) : 1.0
  end

  # Adds what the block gives for each moment. side: -1 is the left, and 1 the right.
  def play(start, length, side = 0.0)
    first = (start * RATE).to_i
    last = [first + (length * RATE).to_i, @size].min
    left, right = [-side, side].map { part(it) }

    (first...last).each do |index|
      value = yield (index - first).fdiv(RATE)

      @left[index] += value * left
      @right[index] += value * right
    end
  end

  # How much of a sound one side gets.
  def part(side) = Math.sqrt((1.0 + side.clamp(-1.0, 1.0)) / 2.0)

  # The low tones have no echo, or they cover all the rest.
  def room(dry, delays)
    wet = dry.dup

    delays.each do |delay|
      line = Array.new(delay, 0.0)
      low = 0.0

      dry.each_with_index do |value, index|
        low += (value - low) * 0.04

        place = index % delay
        old = line[place]
        line[place] = value - low + (old * BACK)
        wet[index] += old * WET
      end
    end

    wet
  end
end

# frozen_string_literal: true

require_relative 'synth'

# The music of the video, written for its scenes. It starts in D minor, with a question. When the bar of rb2c gets its
# color it starts to hope, and with the result it arrives in D major.
#
# A note is its number in MIDI, where 62 is the D in the middle. The time is in seconds, with two beats in each one.
class Music
  LENGTH = 45.0

  # When the scenes start
  CODE = 3.5
  WEIGHT = 12.0
  RACE = 17.5
  RESULT = 29.0
  NAME = 40.5

  # Start, length, bass and the other notes
  DARK = [
    [3.0, 4.0, 38, [57, 62, 65]], [7.0, 2.0, 34, [58, 62, 65]],
    [9.0, 2.0, 31, [58, 62, 67]], [11.0, 2.0, 33, [57, 61, 64]],
    [13.0, 2.0, 38, [57, 62, 65]], [15.0, 2.0, 34, [58, 62, 65]],
    [17.0, 2.0, 31, [58, 62, 67]], [19.0, 2.0, 38, [57, 62, 65]],
    [21.0, 2.0, 34, [58, 62, 65]], [23.0, 2.0, 41, [57, 60, 65]],
    [25.0, 2.0, 36, [60, 64, 67]], [27.0, 1.7, 33, [61, 64, 69]],
  ].freeze

  BRIGHT = [
    [29.0, 2.0, 38, [62, 66, 69]], [31.0, 2.0, 33, [61, 64, 69]],
    [33.0, 2.0, 35, [62, 66, 71]], [35.0, 2.0, 31, [62, 67, 71]],
    [37.0, 2.0, 31, [62, 67, 71]], [39.0, 1.5, 33, [61, 64, 69]],
  ].freeze

  # Start, length, note
  QUESTION = [
    [5.0, 2.0, 62], [7.0, 2.0, 65], [9.0, 2.0, 67], [11.0, 1.0, 64], [12.0, 1.0, 61], [13.0, 2.0, 65], [15.0, 2.0, 62],
    [17.0, 2.0, 67], [19.0, 2.0, 69], [21.0, 2.0, 70], [23.0, 2.0, 72], [25.0, 2.0, 76], [27.0, 1.6, 73],
  ].freeze

  ANSWER = [
    [29.0, 0.5, 74], [29.5, 0.25, 69], [29.75, 0.25, 74], [30.0, 0.75, 78], [30.75, 0.25, 76],
    [31.0, 0.5, 76], [31.5, 0.25, 73], [31.75, 0.25, 76], [32.0, 1.0, 81],
    [33.0, 0.5, 78], [33.5, 0.25, 74], [33.75, 0.25, 78], [34.0, 0.75, 83], [34.75, 0.25, 81],
    [35.0, 0.5, 79], [35.5, 0.5, 78], [36.0, 0.5, 79], [36.5, 0.5, 81],
    [37.0, 0.5, 83], [37.5, 0.5, 81], [38.0, 0.5, 79], [38.5, 0.5, 78],
    [39.0, 0.5, 76], [39.5, 0.25, 78], [39.75, 0.25, 79], [40.0, 0.5, 81],
  ].freeze

  def initialize = @synth = Synth.new(LENGTH)

  def write(path)
    question
    [DARK, BRIGHT].each { |chords| chords.each { chord(*it) } }
    pulse
    drums
    answer
    name

    @synth.write(path)
  end

  private

  # A low note alone, and a hit for each line of the first scene.
  def question
    @synth.string(26, 0.0, 4.0, level: 0.13, attack: 1.2, cut: 320)
    @synth.string(38, 0.0, 4.0, level: 0.1, attack: 1.8, cut: 500)

    [0.2, 1.1, 2.0].each { @synth.hit(it, level: 0.5) }

    QUESTION.each do |start, length, note|
      look = { level: 0.07 + (start * 0.005), cut: 1100 + (start * 40) }

      @synth.string(note, start, length, **look, attack: 0.25, sway: 0.005)
    end
  end

  def chord(start, length, bass, notes)
    low = { level: 0.06 + (start * 0.002), attack: 0.04, cut: 500 }
    high = { level: 0.035 + (start * 0.001), attack: 0.35, cut: 500 + (start * 45) }

    if start >= RESULT
      low = { level: 0.17, attack: 0.04, cut: 800 }
      high = { level: 0.1, attack: 0.05, cut: 2600 }
    end

    @synth.string(bass, start, length, **low)
    notes.each_with_index { |note, place| @synth.string(note, start, length, **high, side: (place - 1) * 0.6) }
  end

  # Short notes that never stop: two for each beat, and four from the race on.
  def pulse
    (DARK + BRIGHT).each do |start, length, _, notes|
      step, level = start < RACE - 0.5 ? [0.25, 1.0] : [0.125, 1.5]
      notes = notes.map { it + 12 } if start >= RESULT

      (length / step).floor.times do |index|
        at = start + (index * step)

        short(notes, at, index % 4, level) if at >= CODE
      end
    end
  end

  def short(notes, at, place, level)
    @synth.pluck(notes[[0, 2, 1, 2][place]], at, level: (place.zero? ? 0.13 : 0.08) * level,
                                                 side: place.even? ? -0.4 : 0.4)
  end

  def drums
    (CODE...WEIGHT).step(0.5) { @synth.tick(it, level: 0.05) }
    [WEIGHT, 14.0, 15.2].each { @synth.hit(it, level: 0.7) }

    race
    climb
    dance
  end

  def race
    (RACE...28.5).step(0.5).each_with_index do |at, index|
      @synth.hit(at, level: index.even? ? 0.5 : 0.3)
      @synth.hit(at + 0.375, level: 0.25) if index % 4 == 3
    end
  end

  # And then there is a breath, before the result.
  def climb
    @synth.rise(26.0, 2.75, level: 0.16)
    [27.0, 27.5, 28.0, 28.25, 28.5].each_with_index { |at, index| @synth.snare(at, level: 0.1 + (index * 0.05)) }
  end

  def dance
    (RESULT...NAME).step(0.5).each_with_index do |at, index|
      @synth.hit(at, level: 0.6)
      @synth.snare(at, level: 0.3) if index.odd?
      @synth.tick(at + 0.25, level: 0.07)
    end
  end

  def answer
    @synth.crash(RESULT, level: 0.2)

    ANSWER.each do |start, length, note|
      @synth.string(note, start, length, level: 0.24, attack: 0.02, cut: 4200, sway: 0.004)
      @synth.string(note - 12, start, length, level: 0.13, attack: 0.02, cut: 2800)
      @synth.bell(note + 12, start, level: 0.08)
    end
  end

  # The last chord, and bells that go up with the name.
  def name
    @synth.crash(NAME, level: 0.22)
    @synth.hit(NAME, level: 0.9)

    [26, 38, 62, 66, 69, 74].each_with_index do |note, place|
      look = { level: note < 50 ? 0.2 : 0.1, side: (place - 2.5) * 0.25 }

      @synth.string(note, NAME, 2.9, **look, attack: 0.03, cut: 2400, tail: 1.5)
    end

    [74, 78, 81, 86, 90, 93, 98].each_with_index do |note, index|
      @synth.bell(note, NAME + (index * 0.125), level: 0.12)
    end
  end
end

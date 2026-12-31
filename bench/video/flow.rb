# frozen_string_literal: true

require_relative 'shapes'
require_relative 'box'

# What `rb2c build` does, and what the file does when it starts. For docs/assets/flow.png
class Flow
  include Shapes

  WIDE = 1600
  TALL = 1200

  CARD = '#1c1e24'
  DARK = '#0e0f12'
  FILES = ['main.rb', 'app/', 'lib/', 'public/', 'Gemfile'].freeze

  def picture
    page = %(xmlns="http://www.w3.org/2000/svg" width="#{WIDE}" height="#{TALL}" viewBox="0 0 #{WIDE} #{TALL}")
    back = '<rect width="100%" height="100%" rx="24" fill="#131418"/>'

    "<svg #{page}>#{back}#{build}#{run}</svg>"
  end

  private

  def build
    [
      head(1, 'rb2c build', 'on your machine, where Ruby and the gems are', 72),
      ways, folder, calculations, rest, needs, file,
    ].join
  end

  def run
    [
      line([[60, 700], [1540, 700]], FAINT, 2),
      head(2, './shop', 'on a machine with no Ruby, no gems and no gcc', 772),
      arrow([336, 985], [376, 985], GREY), arrow([666, 985], [706, 985], GREY),
      opens, starts, calls,
    ].join
  end

  def head(number, command, where, down)
    ball([84, down - 10], 24, INK) + text(number, [84, down], size: 28, bold: true, color: DARK, from: 'middle') +
      text("$ #{command}", [128, down], size: 34, bold: true, font: MONO) +
      text(where, [1540, down], size: 24, color: SOFT, from: 'end')
  end

  # From the folder to the three parts, and from there to the file.
  def ways
    { 230 => BLUE, 425 => RED, 577 => GREY }.map do |down, color|
      bend([314, 385], [386, down], color) + bend([1074, down], [1206, 300], color)
    end.join
  end

  def folder
    files = FILES.each_with_index.map do |name, index|
      text(name, [90, 238 + (index * 48)], size: 26, font: MONO)
    end

    card([60, 130], 250, 510) + text('Your folder', [90, 184], size: 28, bold: true) + files.join +
      lines(['You write no types,', 'and change no code'], [90, 570], 22, SOFT)
  end

  def calculations
    [
      card([400, 130], 670, 200, BLUE),
      text('The methods that calculate become C', [430, 178], size: 28, bold: true),
      code('(1..n).sum { |i| i * i }', [430, 200], 344, RED),
      arrow([784, 230], [822, 230], INK),
      code('t += i * i;', [832, 200], 208, BLUE),
      text('It finds them by itself, and the C compiler does the rest', [430, 302], size: 22, color: SOFT),
    ].join
  end

  def rest
    card([400, 360], 670, 130, RED) + text('All the rest stays Ruby', [430, 412], size: 28, bold: true) +
      text('Rails, the database, the files, each puts', [430, 456], size: 22, color: SOFT)
  end

  def needs
    chips = [['Ruby + YJIT', 430, 190], ['gems', 636, 106], ['libraries', 758, 136]].map do |name, left, wide|
      bar([left, 584], wide, 40, FAINT) + text(name, [left + (wide / 2), 612], size: 22, from: 'middle')
    end

    card([400, 520], 670, 120, GREY) +
      text('And what an app needs to run', [430, 566], size: 28, bold: true) + chips.join
  end

  def file
    Box.draw([1234, 130], 330) + text('shop', [1377, 520], size: 46, bold: true, font: MONO, from: 'middle') +
      text('One file', [1377, 564], size: 28, bold: true, from: 'middle') +
      lines(['A script is 10 MB on a Mac,', 'and 14 MB on Linux'], [1377, 602], 22, SOFT, 'middle')
  end

  def opens
    card([60, 830], 270, 310) + text('It opens itself', [86, 884], size: 28, bold: true) +
      lines(['Into a folder of', 'the cache, and only', 'the first time'], [86, 932], 22, SOFT) +
      text('~/.cache/rb2c', [86, 1106], size: 22, font: MONO)
  end

  def starts
    card([390, 830], 270, 310) + text('Its Ruby starts', [416, 884], size: 28, bold: true) +
      lines(['The one in the file,', 'with its own gems', 'and libraries'], [416, 932], 22, SOFT) +
      text('YJIT is on', [416, 1106], size: 22, font: MONO)
  end

  # The C answers, or gives up and Ruby answers.
  def calls
    [
      card([720, 830], 820, 310),
      text('And each call to a method in C', [750, 884], size: 28, bold: true),
      code('total(1_000)', [750, 926], 190, INK),
      arrow([944, 956], [1000, 956], INK),
      node('C', [1010, 916], BLUE), node('Ruby', [1010, 1036], RED),
      arrow([1144, 956], [1346, 956], BLUE),
      text('sure of the types', [1244, 940], size: 20, color: SOFT, from: 'middle'),
      arrow([1075, 998], [1075, 1026], RED),
      text('not sure? Ruby does it', [1000, 1021], size: 20, color: SOFT, from: 'end'),
      bend([1144, 1076], [1346, 976], RED),
      code('333833500', [1356, 926], 158, INK),
      text('The answer is always the one of Ruby', [1514, 1114], size: 20, color: SOFT, from: 'end'),
    ].join
  end

  def card(at, wide, tall, color = FAINT)
    size = %(width="#{wide}" height="#{tall}" rx="16")

    %(<rect x="#{at[0]}" y="#{at[1]}" #{size} fill="#{CARD}" stroke="#{color}" stroke-width="2"/>)
  end

  def code(words, at, wide, color)
    middle = [at[0] + (wide / 2), at[1] + 38]

    bar(at, wide, 60, DARK) + text(words, middle, size: 22, font: MONO, color:, from: 'middle')
  end

  def node(name, at, color)
    %(<rect x="#{at[0]}" y="#{at[1]}" width="130" height="80" rx="16" fill="#{color}"/>) +
      text(name, [at[0] + 65, at[1] + 51], size: 32, bold: true, color: '#fff', from: 'middle')
  end

  def lines(words, at, size, color, from = 'start')
    words.each_with_index.map { |one, index| text(one, [at[0], at[1] + (index * 32)], size:, color:, from:) }.join
  end

  def arrow(from, to, color) = line([from, to], color, 4) + point(to, color, down: to[0] == from[0])

  # A soft line that leaves and arrives level.
  def bend(from, to, color)
    middle = (from[0] + to[0]) / 2

    %(<path d="M#{from.join(',')}C#{middle},#{from[1]} #{middle},#{to[1]} #{to.join(',')}" fill="none" ) +
      %(stroke="#{color}" stroke-width="4"/>#{point(to, color)})
  end

  def point(at, color, down: false)
    corners = down ? [[-9, -4], [9, -4], [0, 10]] : [[-4, -9], [-4, 9], [10, 0]]
    list = corners.map { |across, below| "#{at[0] + across},#{at[1] + below}" }.join(' ')

    %(<polygon points="#{list}" fill="#{color}"/>)
  end
end

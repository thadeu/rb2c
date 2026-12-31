# frozen_string_literal: true

# The icon: a box of six sides, as the ruby of Ract. The ruby is in its lid, and the terminal at its front, because
# all of the app is in one file.
module Box
  WIDE = 433.0
  TALL = 500.0
  ROUND = 16

  CORNERS = [[216.5, 0], [WIDE, 125], [WIDE, 375], [216.5, TALL], [0, 375], [0, 125]].freeze
  MIDDLE = [216.5, 250].freeze

  # The light comes from the left, above
  SIDES = { [0, 1, nil, 5] => '#ee3a3a', [5, nil, 3, 4] => '#2f86e8', [nil, 1, 2, 3] => '#104a94' }.freeze
  FACES = ['#b51616', '#780808', '#8f0c0c', '#d62424'].freeze
  SHINE = '#ff6a63'

  # On the front, from 0 to 1
  PROMPT = [[[0.24, 0.3], [0.5, 0.5], [0.24, 0.7]], [[0.58, 0.72], [0.82, 0.72]]].freeze
  PEN = 'fill="none" stroke="#fff" stroke-width="22" stroke-linecap="round" stroke-linejoin="round"'

  module_function

  # `at` is the corner above, at the left.
  def draw(at, tall)
    %(<clipPath id="box"><path d="#{outline}"/></clipPath>) +
      %(<g transform="translate(#{at.join(',')}) scale(#{tall.fdiv(TALL).round(4)})">) +
      %(<g clip-path="url(#box)">#{sides}#{ruby}</g>#{prompt}</g>)
  end

  # Only the icon, with the room around it that it needs on a page.
  def picture
    page = 'xmlns="http://www.w3.org/2000/svg" width="560" height="560" viewBox="0 0 560 560"'

    "<svg #{page}><title>rb2c</title>#{draw([63.5, 30], TALL)}</svg>"
  end

  def sides = SIDES.map { |places, color| face(places.map { it ? CORNERS[it] : MIDDLE }, color) }.join

  def ruby
    outer = lid(0.62)
    inner = lid(0.3)
    faces = FACES.each_with_index.map do |color, index|
      after = (index + 1) % 4

      face([outer[index], outer[after], inner[after], inner[index]], color)
    end

    faces.join + face(inner, SHINE)
  end

  # Four places of the lid, from its middle.
  def lid(size)
    [[0, -size], [size, 0], [0, size], [-size, 0]].map { |right, down| [216.5 * (1 + right), 125 * (1 + down)] }
  end

  def prompt
    PROMPT.map do |places|
      points = places.map { |right, down| [right * 216.5, 125 + (down * 250) + (right * 125)] }

      %(<polyline points="#{list(points)}" #{PEN}/>)
    end.join
  end

  # The line has the color of the face, so no gap shows between two of them
  def face(points, color)
    %(<polygon points="#{list(points)}" fill="#{color}" stroke="#{color}"/>)
  end

  def list(points) = points.map { |point| point.map { it.round(1) }.join(',') }.join(' ')

  # The six sides, with round corners.
  def outline
    parts = CORNERS.each_with_index.map do |corner, index|
      from, to = [CORNERS[index - 1], CORNERS[(index + 1) % 6]].map { near(corner, it) }

      "#{from.join(',')}Q#{corner.join(',')} #{to.join(',')}"
    end

    "M#{parts.join('L')}Z"
  end

  def near(corner, other)
    far = Math.hypot(other[0] - corner[0], other[1] - corner[1])

    corner.zip(other).map { |one, two| (one + ((two - one) * ROUND / far)).round(1) }
  end
end

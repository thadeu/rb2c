# frozen_string_literal: true

require_relative 'shapes'

# The ruby of the logo, seen from the front: five faces above, and three below.
module Gem2D
  # On a page of 200 x 178
  PLACES = {
    a: [50, 0], b: [100, 0], c: [150, 0],
    d: [0, 58], e: [60, 58], f: [140, 58], g: [200, 58],
    h: [100, 178],
  }.freeze

  # The light comes from the left, above
  FACES = {
    dae: Shapes::RED, abe: '#ff8a7d', ebf: '#f9695f', bcf: Shapes::RED, cgf: '#d93a3c',
    deh: '#d93a3c', efh: Shapes::RED, fgh: '#b7262f',
  }.freeze

  def self.draw(at, wide)
    FACES.map do |face, color|
      points = face.to_s.chars.map { place(it.to_sym, at, wide.fdiv(200)) }.join(' ')

      # The line has the color of the face, so no gap shows between two of them
      %(<polygon points="#{points}" fill="#{color}" stroke="#{color}" stroke-width="0.6" stroke-linejoin="round"/>)
    end.join
  end

  def self.place(name, at, scale)
    PLACES[name].zip(at).map { |place, start| (start + (place * scale)).round(2) }.join(',')
  end
end

# frozen_string_literal: true

require 'cgi/escape'

# What the scenes draw with. The page is 1280 x 720.
module Shapes
  WIDTH = 1280
  HEIGHT = 720
  EDGE = 64

  INK = '#f2f2f2'
  SOFT = '#9b9da3'
  FAINT = '#34363c'
  GREY = '#8d9097'
  RED = '#f0524b'
  BLUE = '#3f97f6'

  # The same colors on a white page
  DARK = '#131418'
  WHITE = '#ffffff'
  ON_WHITE = { INK => '#15171c', SOFT => '#5d6069', FAINT => '#d9dbe0',
               GREY => '#7d818a', RED => '#d9332c', BLUE => '#1f74d8', }.freeze

  SANS = 'Helvetica Neue, Helvetica, Arial, sans-serif'
  MONO = 'Menlo, monospace'

  # `from` is start, middle or end
  STYLE = { size: 20, color: INK, from: 'start', bold: false, font: SANS }.freeze

  # A line of words. `at` is where it is.
  def text(words, at, **style)
    STYLE.merge(style) => { size:, color:, from:, bold:, font: }

    %(<text x="#{at[0].round(1)}" y="#{at[1].round(1)}" font-family="#{font}" font-size="#{size}" fill="#{color}" ) +
      %(font-weight="#{bold ? 700 : 400}" text-anchor="#{from}" xml:space="preserve">) +
      %(#{CGI.escapeHTML(words.to_s)}</text>)
  end

  def title(words, at, **) = text(words, at, size: 38, bold: true, **)
  def note(words, at, color: SOFT, **) = text(words, at, size: 18, color:, **)

  def ball(at, size, color) = %(<circle cx="#{at[0].round(1)}" cy="#{at[1].round(1)}" r="#{size}" fill="#{color}"/>)

  def bar(at, wide, tall, color)
    %(<rect x="#{at[0]}" y="#{at[1]}" width="#{wide.round(1)}" height="#{tall}" rx="4" fill="#{color}"/>)
  end

  def line(points, color, wide = 2)
    list = points.map { |across, down| "#{across.round(1)},#{down.round(1)}" }.join(' ')

    %(<polyline points="#{list}" fill="none" stroke="#{color}" stroke-width="#{wide}" stroke-linejoin="round"/>)
  end

  def show(level, *parts) = level.positive? ? %(<g opacity="#{level.round(3)}">#{parts.join}</g>) : ''

  # From 0 to 1: it starts at `start`, and takes `length` seconds. Slower at the end.
  def grow(time, start, length = 0.5) = 1 - ((1 - ((time - start) / length).clamp(0.0, 1.0))**3)

  def commas(number) = number.to_s.gsub(/(\d)(?=(\d{3})+\z)/, '\1,')
end

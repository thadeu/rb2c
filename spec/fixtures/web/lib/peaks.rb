# frozen_string_literal: true

module Peaks
  def self.loud(count) = Math.sqrt((0...count).sum { |i| Math.sin(i / 9.0)**2 } / count)
end

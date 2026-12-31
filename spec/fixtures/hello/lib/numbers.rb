# frozen_string_literal: true

module Numbers
  def self.squares(count) = (1..count).sum { |number| number * number }
end

# frozen_string_literal: true

# Ruby comes with a gem of this name, and the one of the Gemfile has to win.
module Find
  VERSION = '99.0.0'

  def self.total(text) = text.each_byte.sum { |byte| byte }
end

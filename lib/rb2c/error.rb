# frozen_string_literal: true

module RB2C
  # What the user has to fix.
  class Error < StandardError
  end

  # The Ruby of the app cannot run in a pack.
  class OldRuby < Error
  end
end

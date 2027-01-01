# frozen_string_literal: true

module RB2C
  VERSION = '0.1.1'

  # The commit that the file of rb2c was made from. Only packaging/self.sh writes it.
  COMMIT = (File.read("#{__dir__}/commit").strip.freeze if File.file?("#{__dir__}/commit"))
end

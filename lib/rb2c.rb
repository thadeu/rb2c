# frozen_string_literal: true

require 'rb2c/version'
require 'rb2c/unit'
require 'rb2c/builder'
require 'rb2c/packer'
require 'rb2c/audit'
require 'rb2c/check'
require 'rb2c/docker'

# Compiles the Ruby methods that only calculate to C, with no types written, and leaves the rest to CRuby.
module RB2C
end

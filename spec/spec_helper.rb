# frozen_string_literal: true

require 'open3'
require 'rb2c'
require 'rb2c/cli'
require 'tmpdir'

# What the specs share.
module Helpers
  FIXTURES = File.expand_path('fixtures', __dir__)
  EXE = File.expand_path('../exe/rb2c', __dir__)

  def unit(source)
    Dir.mktmpdir do |folder|
      File.write("#{folder}/code.rb", source)

      RB2C::Compiler::Unit.new(["#{folder}/code.rb"])
    end
  end

  # The titles of the methods that become C.
  def in_c(source) = unit(source).entries.keys.map(&:title)

  # Why the only method of the source stays in Ruby.
  def reason(source) = unit(source).skipped.values.first

  def ruby(*) = Open3.capture2e(RbConfig.ruby, '-W0', *)
end

RSpec::Matchers.define_negated_matcher :not_include, :include

RSpec.configure do |config|
  config.disable_monkey_patching!
  config.order = :random
  Kernel.srand config.seed

  config.include Helpers

  config.before(:each, :linux) { skip 'only for Linux: use make test' unless RB2C::Machine::Target.here.os == 'linux' }
  config.before(:each, :mac) { skip 'only for a Mac' unless RB2C::Machine::Target.here.os == 'darwin' }
  config.before(:each, :runtime) do
    skip 'needs the runtime: use make test' unless File.directory?(RB2C::Builder::RUNTIME)
  end
end

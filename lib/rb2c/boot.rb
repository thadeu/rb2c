# frozen_string_literal: true

# Runs first in the binary: `require` finds the files that are inside it.
module RB2C
  ROOT = '/rb2c'
  DONE = {} # rubocop:disable Style/MutableConstant

  def self.load(path)
    path += '.rb' unless path.end_with?('.rb')
    return DONE[path] && false if DONE.key?(path)

    code = code(path) or return
    DONE[path] = true
    $LOADED_FEATURES << path
    RubyVM::InstructionSequence.load_from_binary(code).eval

    true
  end
end

# rubocop:disable-next Style/OneClassPerFile
module Kernel
  alias rb2c_require require
  alias rb2c_relative require_relative

  def require(name)
    found = RB2C.load(name.start_with?('/') ? name : "#{RB2C::ROOT}/lib/#{name}")

    found.nil? ? rb2c_require(name) : found
  end

  def require_relative(name)
    path = File.expand_path(name, File.dirname(caller_locations(1, 1).first.path))
    found = RB2C.load(path)

    found.nil? ? rb2c_require(path) : found
  end

  private :require, :require_relative, :rb2c_require, :rb2c_relative
end

# As in a pack: what stays in Ruby gets the JIT
RubyVM::YJIT.enable if defined?(RubyVM::YJIT) && ENV['RUBY_YJIT_ENABLE'] != '0'

# Nothing comes from a Ruby of the machine
$LOAD_PATH.replace(["#{RB2C::ROOT}/lib"])
$0 = 'app'
RB2C.load("#{RB2C::ROOT}/app/main")

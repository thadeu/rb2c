# frozen_string_literal: true

# Runs in the Ruby of `rb2c run` and `rb2c test`. When Ruby loads a file with methods in C, it gets the text that calls
# the C, with the same name and the same lines.

folder = ENV.fetch('RB2C_SWAP')
paths = File.readlines("#{folder}/files", chomp: true)
swapped = paths.each_with_index.to_h { |path, index| [path, "#{folder}/#{index}.rb"] }

require Dir["#{folder}/rb2c_app.{so,bundle}"].first

swap = Module.new do
  define_method(:load_iseq) do |path|
    real = File.realpath(path)
    other = swapped[real]
    next (super(path) if defined?(super)) unless other

    # For `rb2c test`, which says how many files the tests did load
    File.write("#{other}.loaded", '')
    RubyVM::InstructionSequence.compile(File.read(other, encoding: 'UTF-8'), path, real)
  end
end

# Bootsnap also gives Ruby the text of a file, from its cache. It comes later, and this one has to stay the first.
loader = RubyVM::InstructionSequence.singleton_class
loader.prepend(swap)
loader.define_singleton_method(:prepend) { |*list| super(*list) && super(swap.clone) }

# frozen_string_literal: true

# Runs in the Ruby of the runtime, because only the same Ruby can read its bytecode. The folder has 0.rb, 1.rb...
# and `names`, with the path that each one has inside the binary.
folder = ARGV.fetch(0)

File.readlines("#{folder}/names", chomp: true).each_with_index do |name, index|
  code = File.read("#{folder}/#{index}.rb", encoding: 'UTF-8')

  File.binwrite("#{folder}/#{index}.bin", RubyVM::InstructionSequence.compile(code, name, name).to_binary)
end

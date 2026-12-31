# frozen_string_literal: true

# The rule of the project: with C or without it, a program prints the same. The app of fixtures/cases calls each
# method with good and bad arguments, and prints the values and the errors.
RSpec.describe 'The same answers as Ruby' do
  it 'for thousands of calls: overflow, NaN, wrong types, errors, threads and Ractors' do
    Dir.mktmpdir do |folder|
      app = "#{Helpers::FIXTURES}/cases/main.rb"
      builder = RB2C::Builder.new(app, folder)
      builder.extension

      # They do not depend on each other, so they run at the same time
      runs = [app, "#{folder}/main.rb"].map { |path| Thread.new { ruby(path) } }
      (expected, first), (found, second) = runs.map(&:value)

      expect(first).to be_success, -> { expected.lines.last(5).join }
      expect(second).to be_success, -> { found.lines.last(5).join }
      expect(expected.lines.size).to be > 119_000
      expect(builder.unit.entries.size).to be >= 95

      different = expected.lines.zip(found.lines).reject { |one, other| one == other }
      expect(different.first(10)).to eq([])
      expect(found.lines.size).to eq(expected.lines.size)
    end
  end
end

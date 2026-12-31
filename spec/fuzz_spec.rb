# frozen_string_literal: true

require_relative '../fuzz/round'

# Random methods with random arguments. `make fuzz` runs new ones for a minute, and here they are always the same.
RSpec.describe Fuzz::Round, :linux do
  it 'finds no other answer than the one of Ruby' do
    results = [1, 2].map { described_class.new(it).run }

    expect(results.flat_map(&:different)).to eq([])

    # It is only a test when the C did a good part of the work
    expect(results.map(&:compiled)).to all(be > 70)
    expect(results.map(&:inside)).to all(be > 2_000)
  end

  it 'writes the same program for the same seed' do
    first, second, other = [7, 7, 8].map { Fuzz::Maker.new(it, 20).program('') }

    expect(first).to eq(second)
    expect(first).not_to eq(other)
  end
end

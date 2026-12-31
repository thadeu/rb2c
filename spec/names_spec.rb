# frozen_string_literal: true

RSpec.describe 'the names of the methods' do
  def names(one) = one.instance_methods(false) + one.private_instance_methods(false)

  # A class takes its parts from modules. Two with the same name would run the wrong one, and Ruby says nothing.
  it 'are not the same in a class and in its modules' do
    classes = RB2C.constants.map { RB2C.const_get(it) }.grep(Class)
    twice = classes.flat_map do |one|
      parts = [one, *one.included_modules.select { it.name.to_s.start_with?('RB2C::') }]

      parts.flat_map { names(it) }.tally.select { |_, times| times > 1 }.keys.map { "#{one}##{it}" }
    end

    expect(twice - ['RB2C::Packer#initialize']).to eq([])
  end
end

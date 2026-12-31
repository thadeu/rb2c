# frozen_string_literal: true

# When rb2c is itself a pack, the programs of the machine have to get the variables of the person.
RSpec.describe RB2C::Machine::Outside do
  let(:one) { Class.new { include RB2C::Machine::Outside }.new }

  def outside(variables)
    Dir.mktmpdir do |root|
      File.write("#{root}/env", "RUBYLIB:=$ROOT/lib\nSSL_CERT_FILE?=$ROOT/cert\nBUNDLE_ONLY!=\nLANG?=C.UTF-8\n")
      stub_const('ENV', { 'RB2C_ROOT' => root }.merge(variables.transform_values { it.sub('ROOT', root) }))

      one.send(:outside)
    end
  end

  it 'gives back what the pack changed' do
    given = outside('RUBYLIB' => 'ROOT/lib:/mine', 'RB2C_WAS_RUBYLIB' => '/mine', 'SSL_CERT_FILE' => 'ROOT/cert')

    expect(given).to eq('RUBYLIB' => '/mine', 'SSL_CERT_FILE' => nil, 'BUNDLE_ONLY' => nil, 'RB2C_ROOT' => nil)
  end

  it 'does not touch what is of the person' do
    given = outside('BUNDLE_PATH' => '/gems', 'BUNDLE_WITHOUT' => 'test', 'SSL_CERT_FILE' => '/my/cert')

    expect(given.keys).to contain_exactly('RUBYLIB', 'BUNDLE_ONLY', 'RB2C_ROOT')
  end

  it 'changes nothing when rb2c is not a pack' do
    stub_const('ENV', { 'RUBYLIB' => '/mine' })

    expect(one.send(:outside)).to eq({})
  end
end

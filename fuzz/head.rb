# frozen_string_literal: true

# The first lines of each random program: what a call prints. The arguments are there too, as they are after the call.
$stdout.sync = true if ENV['SYNC']

def show(value)
  case value
  when Float then value.nan? ? 'NaN' : [value].pack('G').unpack1('H*')
  when Array then "[#{value.map { show(it) }.join(' ')}]"
  when String then "#{value.encoding}#{' frozen' if value.frozen?} #{value.unpack1('H*')}"
  else value.inspect
  end
end

def call(name, state, args, keys = {})
  result = begin
    show(Box.new(*state).public_send(name, *args, **keys))
  rescue StandardError => e
    "#{e.class}: #{e.message}"
  end

  puts "#{name} #{result} after #{show(args + keys.values)}"
end

# How many calls went to Ruby, because the C gave up. With a default or a keyword, the method runs, and asks the C
if ENV['COUNT']
  back = 0
  TracePoint.new(:call) { back += 1 if it.method_id.match?(/\Af\d+\z/) }.enable
  TracePoint.new(:c_return) do |point|
    back -= 1 if point.method_id.start_with?('try_') && !RB2C::STAY.equal?(point.return_value)
  end.enable
  at_exit { File.write(ENV['COUNT'], back.to_s) }
end

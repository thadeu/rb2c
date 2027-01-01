# frozen_string_literal: true

# Every Ruby of a packed app loads this first.

# Ruby looks for its library where it was built, or next to /proc/self/exe (which is lib/ld.so on Linux) when built
# with --enable-load-relative. RUBYLIB lets it start, but it comes before the gems, and then a newer gem such as json
# would lose to the one that comes with Ruby. So the folders go to the places that they normally have.
moved = "#{__dir__}/ruby/lib/ruby"
ours = ENV.fetch('RUBYLIB', '').split(':').select { it.start_with?(moved) }
from = ["#{File.read("#{__dir__}/prefix")}/", "#{__dir__}/lib/ruby/"]

$LOAD_PATH.shift while ours.include?($LOAD_PATH.first)
$LOAD_PATH.map! do |path|
  prefix = from.find { path.start_with?(it) }
  prefix ? "#{moved}/#{path.delete_prefix(prefix)}" : path
end
$LOAD_PATH.concat(ours - $LOAD_PATH)

# Ract is in every file. It comes last, so the one of a Gemfile wins.
$LOAD_PATH << "#{__dir__}/ract" if File.directory?("#{__dir__}/ract")

# Rails and Rake start this Ruby again with the path that it says. On Linux, only the one in bin/ finds its libraries.
RbConfig::CONFIG['bindir'] = "#{__dir__}/bin"

# A small machine has no time zones, and TZInfo only looks for them in the system.
unless File.directory?('/usr/share/zoneinfo')
  zones = "#{__dir__}/share/zoneinfo"

  trace = TracePoint.new(:end) do |point|
    next unless point.self.is_a?(Module) && point.self.name == 'TZInfo::DataSources::ZoneinfoDataSource'

    trace.disable
    point.self.search_path = [zones]
  end

  trace.enable if File.directory?(zones)
end

# What stays in Ruby gets the JIT. RUBY_YJIT_ENABLE=0 turns it off, and with ZJIT there is no place for it.
if defined?(RubyVM::YJIT) && ENV['RUBY_YJIT_ENABLE'] != '0' && !(defined?(RubyVM::ZJIT) && RubyVM::ZJIT.enabled?)
  RubyVM::YJIT.enable
end

native = Dir["#{__dir__}/native/rb2c_app.{so,bundle}"].first
require native if native

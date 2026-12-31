# frozen_string_literal: true

# Runs first in a packed app, and decides what the arguments mean.
#
#   ./app                   the command of the app, such as puma
#   ./app rails db:migrate  a command of bin/, or of a gem
#   ./app --env .env        the same, with the variables of a file. RB2C_ENV=.env does it for a tool too
#   ./tool any arguments    for a tool, all of them go to its only command

# A gem that is loaded here would win over the version in the Gemfile, so there is no `require` before Bundler.
kind, *command = File.read("#{__dir__}/command").split("\n")
app = "#{__dir__}/app"
web = kind == 'web'

# DATA/versions/ID is this version. What the app writes is in DATA
data = File.expand_path('../..', __dir__)

File.readlines("#{__dir__}/keep", chomp: true).each do |name|
  Dir.mkdir("#{data}/#{name}")
rescue Errno::EEXIST
  next
end

variables = ENV.delete('RB2C_ENV')

if web && ARGV.first&.match?(/\A--env(=|\z)/)
  variables = ARGV.shift[/=(.*)/, 1] || ARGV.shift
  abort 'rb2c: --env needs a file, such as .env' if variables.to_s.empty?
end

if variables
  require "#{__dir__}/env_file"

  usual = File.readlines("#{__dir__}/env", chomp: true).filter_map { it.split('?=', 2) if it.match?(/\A\w+\?=/) }.to_h

  begin
    RB2C::EnvFile.load(variables, usual)
  rescue SystemCallError, RB2C::EnvFile::Wrong => e
    abort "rb2c: --env: #{e.message}"
  end
end

if web
  Dir.chdir(app)

  command = ARGV.dup unless ARGV.empty?
  ARGV.replace(command.drop(1))
end

name = command.first
file = ["#{app}/#{name}", "#{app}/bin/#{name}"].find { File.file?(it) }

if file.nil? && web
  require 'bundler/setup'

  file = begin
    Bundler.rubygems.find_bin_path?(name) if Bundler.rubygems.respond_to?(:find_bin_path?)
  rescue Gem::Exception
    nil
  end
  file ||= Gem.loaded_specs.each_value.find { it.executables.include?(name) }&.bin_file(name)
end

abort "rb2c: there is no command `#{name}` in this app" unless file

first = File.open(file, 'rb') { it.gets.to_s }
programs = ["\x7FELF".b, "\xCF\xFA\xED\xFE".b, "\xCA\xFE\xBA\xBE".b]
exec(file, *ARGV) if first.start_with?(*programs) || (first.start_with?('#!') && !first.include?('ruby'))

# Ruby gives DATA only to the file that it starts with
text = File.binread(file)
place = text =~ /^__END__\r?\n/ && Regexp.last_match.end(0)
Object.const_set(:DATA, File.new(file).tap { it.seek(place) }) if place

# The app asks for a group of gems that `BUNDLE_WITHOUT` left out of the build. Bundler says it in 100 lines.
missing = lambda do |error|
  left = ENV.fetch('BUNDLE_WITHOUT', '').split(/[: ]/).map(&:to_sym)
  name = error.message[/load the gem '(.+?)'/, 1]
  gem = Bundler.definition.dependencies.find { [*(it.autorequire || it.name)].include?(name) }

  gem.groups if gem && (gem.groups - left).empty?
end

$0 = file

begin
  load file
rescue StandardError => e
  groups = missing.call(e) if defined?(Bundler::GemRequireError) && e.is_a?(Bundler::GemRequireError)
  raise unless groups

  abort "rb2c: the app asks for its gems of #{groups.join(' and ')}, and this file was built with BUNDLE_WITHOUT, " \
        'that leaves them out. Say where it runs, as in RACK_ENV=production, or build it with them'
end

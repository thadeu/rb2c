# frozen_string_literal: true

# Runs first in a packed app, and decides what the arguments mean.
#
#   ./app                   the command of the app, such as bin/rails server
#   ./app rails db:migrate  a command of bin/, or of a gem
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

$0 = file
load file

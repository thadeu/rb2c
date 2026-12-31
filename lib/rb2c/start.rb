# frozen_string_literal: true

# Runs first in a pack, and decides what the arguments mean.
#
#   ./shop any arguments       with a main.rb, all of them go to it, in the folder of the person
#   ./shop rails db:migrate    without one, the first is a command of the app or of a gem, in the folder of the app
#   ./shop --env .env rails s  the same, with the variables of a file. RB2C_ENV=.env does it with a main.rb too

# A gem that is loaded here would win over the version in the Gemfile, so there is no `require` before Bundler.
app = "#{__dir__}/app"
name = File.read("#{__dir__}/main")
variables = ENV.delete('RB2C_ENV')
shown = ENV.delete('RB2C_NAME')

if name.empty? && ARGV.first&.match?(/\A--env(=|\z)/)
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

if name.empty?
  name = ARGV.shift

  abort <<~TEXT unless name
    rb2c: there is no main.rb available

    Say what to run, or build it again with a main.rb:

      #{shown} bin/rails server    # Rails
      #{shown} hanami server       # Hanami
      #{shown} bin/worker          # your own app
  TEXT

  Dir.chdir(app)
end

# The `bin/bundle` of an app asks for the version of its Gemfile.lock, and the pack has only its own
own = name == 'bundle' ? [] : ["#{app}/#{name}", "#{app}/bin/#{name}"]
file = [*own, "#{__dir__}/bin/#{name}"].find { File.file?(it) }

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

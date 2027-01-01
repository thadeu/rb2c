# frozen_string_literal: true

# Makes the files of a release, from the ones that are there of tmp/dist/{darwin,linux}-{arm64,amd64}/rb2c:
#
#   tmp/dist/rb2c-vX-linux-arm64.tar.gz and the others, checksums.txt, and rb2c.rb for the tap of Homebrew
#
# RB2C_URL is where the files will be, to try them before a release.

require 'digest'
require 'erb'
require 'fileutils'
require_relative '../lib/rb2c/version'

DIST = File.expand_path('../tmp/dist', __dir__)
TAG = "v#{RB2C::VERSION}".freeze
SITE = ENV.fetch('RB2C_URL', "https://github.com/thadeu/rb2c/releases/download/#{TAG}")
ALL = ['darwin-arm64', 'darwin-amd64', 'linux-arm64', 'linux-amd64'].freeze

def file(platform) = "rb2c-#{TAG}-#{platform}.tar.gz"

def url(platform) = "#{SITE}/#{file(platform)}"

# All the files of an archive are in one folder with its name.
def archive(platform)
  name = File.basename(file(platform), '.tar.gz')

  Dir.chdir(DIST) do
    FileUtils.rm_rf(name)
    FileUtils.mkdir_p(name)
    FileUtils.cp(["#{__dir__}/../LICENSE", "#{__dir__}/../README.md"], name)
    yield name

    system('tar', '-czf', "#{name}.tar.gz", name, exception: true)
    FileUtils.rm_rf(name)
  end

  Digest::SHA256.file("#{DIST}/#{file(platform)}").hexdigest
end

ready = ALL.select { File.file?("#{DIST}/#{it}/rb2c") }
sums = ready.to_h { |platform| [platform, archive(platform) { FileUtils.cp("#{platform}/rb2c", it) }] }

File.write("#{DIST}/checksums.txt", sums.map { |platform, sum| "#{sum}  #{file(platform)}\n" }.join)
File.write("#{DIST}/rb2c.rb", ERB.new(File.read("#{__dir__}/formula.rb.erb"), trim_mode: '-').result(binding))

sums.each_key do |platform|
  puts format('  %<name>s: %<size>.1f MB', name: file(platform), size: File.size("#{DIST}/#{file(platform)}") / 1e6)
end

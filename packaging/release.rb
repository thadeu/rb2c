# frozen_string_literal: true

# Makes the files of a release, from tmp/dist/linux-arm64/rb2c and tmp/dist/linux-amd64/rb2c:
#
#   tmp/dist/rb2c-vX-linux-arm64.tar.gz, -linux-amd64 and -darwin, checksums.txt, and rb2c.rb for the tap of Homebrew
#
# RB2C_URL is where the files will be, to try them before a release.

require 'digest'
require 'erb'
require 'fileutils'
require_relative '../lib/rb2c/version'

DIST = File.expand_path('../tmp/dist', __dir__)
TAG = "v#{RB2C::VERSION}".freeze
SITE = ENV.fetch('RB2C_URL', "https://github.com/thadeu/rb2c/releases/download/#{TAG}")
LINUX = ['linux-arm64', 'linux-amd64'].freeze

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

    system('tar', '--owner=0', '--group=0', '-czf', "#{name}.tar.gz", name, exception: true)
    FileUtils.rm_rf(name)
  end

  Digest::SHA256.file("#{DIST}/#{file(platform)}").hexdigest
end

sums = LINUX.to_h { |platform| [platform, archive(platform) { FileUtils.cp("#{platform}/rb2c", it) }] }

sums['darwin'] = archive('darwin') do |folder|
  FileUtils.cp_r(LINUX, folder)
  File.write("#{folder}/rb2c", File.read("#{__dir__}/mac.sh").sub('@VERSION@', RB2C::VERSION))
  File.chmod(0o755, "#{folder}/rb2c")
end

File.write("#{DIST}/checksums.txt", sums.map { |platform, sum| "#{sum}  #{file(platform)}\n" }.join)
File.write("#{DIST}/rb2c.rb", ERB.new(File.read("#{__dir__}/formula.rb.erb")).result(binding))

sums.each_key do |platform|
  puts format('  %<name>s: %<size>.1f MB', name: file(platform), size: File.size("#{DIST}/#{file(platform)}") / 1e6)
end

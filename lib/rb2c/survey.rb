# frozen_string_literal: true

# Runs in the Ruby of the app, and says where that Ruby and the gems of the app are.
#
#   ruby survey.rb folder [csv sinatra...]
#
# Without a Gemfile, the names are what the code requires, and they say which gems it needs.

require 'json'
require 'rbconfig'

folder, *names = ARGV
config = RbConfig::CONFIG
bundled = File.file?("#{folder}/Gemfile")
specs = []

if bundled
  ENV['BUNDLE_GEMFILE'] ||= "#{folder}/Gemfile"
  require 'bundler'

  specs = Bundler.load.specs.to_a
else
  found = {}
  add = lambda do |spec|
    next if spec.nil? || found.key?(spec.name)

    found[spec.name] = spec
    spec.runtime_dependencies.each { add.call(it.matching_specs.max_by(&:version)) }
  end

  names.each { add.call(Gem::Specification.find_by_path(it)) }
  specs = found.values
end

gems = specs.reject { it.respond_to?(:default_gem?) && it.default_gem? }.map do |spec|
  git = bundled && spec.source.is_a?(Bundler::Source::Git)
  path = bundled && !git && spec.source.is_a?(Bundler::Source::Path)

  # The app has its real path too, so it is clear if a gem is inside of it
  dir = path ? File.realpath(spec.full_gem_path) : spec.full_gem_path

  { name: spec.full_name, gem: spec.name, dir:, base: spec.base_dir, spec: spec.loaded_from,
    ext: spec.extension_dir, git:, path:, }
end

puts JSON.generate(
  version: RUBY_VERSION,
  ruby: RbConfig.ruby,
  libruby: "#{config['libdir']}/#{config['LIBRUBY_SO']}",
  soname: config['LIBRUBY_SONAME'],
  library: config['rubylibdir'],
  prefix: config['rubylibprefix'],
  api: config['ruby_version'],
  arch: config['arch'],
  default: Gem.default_dir,
  extensions: Gem.extension_api_version,
  platform: Gem::Platform.local.to_s,
  headers: config.values_at('rubyhdrdir', 'rubyarchhdrdir'),
  without: bundled ? Bundler.settings[:without].join(':') : nil,
  commands: specs.flat_map { |spec| spec.executables.map { [it, spec.name] } }.reverse.to_h,
  gems:
)

# frozen_string_literal: true

require_relative 'lib/rb2c/version'

Gem::Specification.new do |spec|
  spec.name = 'rb2c'
  spec.version = RB2C::VERSION

  spec.authors = ['Thadeu Esteves Jr']
  spec.summary = 'Compiles the Ruby methods that calculate to C, with no types written'
  spec.description = 'Finds the methods that only work with numbers, compiles them to C, and leaves the rest to ' \
                     'CRuby. Makes an extension, or one binary with Ruby inside.'
  spec.homepage = 'https://github.com/thadeu/rb2c'
  spec.license = 'MIT'

  spec.required_ruby_version = '>= 4.1'

  spec.metadata['source_code_uri'] = spec.homepage
  spec.metadata['changelog_uri'] = "#{spec.homepage}/blob/main/CHANGELOG.md"
  spec.metadata['rubygems_mfa_required'] = 'true'

  spec.files = Dir['lib/**/*.{rb,c}', 'exe/*', 'CHANGELOG.md', 'LICENSE', 'README.md', base: __dir__]
  spec.bindir = 'exe'
  spec.executables = ['rb2c']
  spec.require_paths = ['lib']

  spec.add_dependency 'prism', '>= 1.0'
  spec.add_dependency 'ract', '~> 1.1'
end

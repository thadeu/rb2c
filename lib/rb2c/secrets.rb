# frozen_string_literal: true

module RB2C
  # The files that are a secret by their name. This only finds them: the developer says what goes into the pack.
  module Secrets
    NAMES = ['.env', '.env.*', '*.key', '.netrc', '.npmrc', '.pgpass'].freeze
    EXAMPLES = ['.env.example', '.env.sample', '.env.template'].freeze

    def self.secret?(app, path)
      name = File.basename(path)
      return false if EXAMPLES.include?(name)
      return true if path == '.kamal/secrets' || path.start_with?('.kamal/secrets.')

      # A .pem can also be a public key
      named?(name) || (name.end_with?('.pem') && File.binread("#{app}/#{path}").include?('PRIVATE KEY'))
    end

    def self.named?(name) = NAMES.any? { File.fnmatch(it, name, File::FNM_DOTMATCH) }
  end
end

# frozen_string_literal: true

require 'rb2c/packer/ignore'

module RB2C
  class Audit
    # The files that are a secret by their name. This only finds them: the developer says what goes into the pack.
    module Secrets
      NAMES = ['.env', '.env.*', '*.key', '.netrc', '.npmrc', '.pgpass'].freeze
      DATABASE = /\.(sqlite3?|db)(-\w+)?\z/
      EXAMPLES = ['.env.example', '.env.sample', '.env.template'].freeze

      def self.secret?(app, path)
        name = File.basename(path)
        return false if EXAMPLES.include?(name)
        return true if path == '.kamal/secrets' || path.start_with?('.kamal/secrets.')

        return local?(app, path) if name.match?(DATABASE)

        # A .pem can also be a public key
        named?(name) || (name.end_with?('.pem') && File.binread("#{app}/#{path}").include?('PRIVATE KEY'))
      end

      # The app can need a database that is in git, as a list of cities. One that git leaves out has the data of a
      # developer.
      def self.local?(app, path)
        git = Packer::Ignore.of("#{app}/.gitignore")
        parts = path.split('/')

        parts.each_index.any? { |last| git.hidden?(parts[0..last].join('/'), folder: last < parts.size - 1) }
      end

      def self.named?(name) = NAMES.any? { File.fnmatch(it, name, File::FNM_DOTMATCH) }
    end
  end
end

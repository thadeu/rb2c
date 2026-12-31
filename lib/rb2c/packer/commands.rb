# frozen_string_literal: true

module RB2C
  class Packer
    # The programs in the `bin` of a pack, which is first in its PATH: `ruby`, `bundle`, and the ones of the gems. So a
    # program that the app starts, as in `exec 'bundle exec sidekiq'`, is of the pack, and never of the machine.
    module Commands
      # With another version in the Gemfile.lock, Bundler would install that one and start again
      BUNDLE = <<~RUBY
        #!/usr/bin/env ruby
        # frozen_string_literal: true

        require 'bundler/version'

        ENV['BUNDLER_VERSION'] = Bundler::VERSION
        load Gem.bin_path('bundler', 'bundle')
      RUBY

      GEM = <<~RUBY
        #!/usr/bin/env ruby
        # frozen_string_literal: true

        require 'bundler/setup' if ENV['BUNDLE_GEMFILE']

        load Gem.activate_bin_path(%<gem>p, %<name>p, '>= 0.a')
      RUBY

      private

      def write_commands
        ['bundle', 'bundler'].each { write_command(it, BUNDLE) }

        @ruby[:commands].each { |name, gem| write_command(name, format(GEM, gem:, name: name.to_s)) }
      end

      # A gem cannot take the place of `ruby` or of `bundle`.
      def write_command(name, text)
        path = "#{@root}/bin/#{name}"

        File.write(path, text, perm: 0o755) unless File.exist?(path)
      end
    end
  end
end

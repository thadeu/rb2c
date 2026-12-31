# frozen_string_literal: true

require 'rb2c/error'

module RB2C
  module Machine
    # The system and the machine that will run the file, with the names of Go: linux/amd64, darwin/arm64.
    Target = Data.define(:os, :arch) do
      def self.here
        new(RUBY_PLATFORM.include?('darwin') ? 'darwin' : RUBY_PLATFORM[/linux|\w+\z/],
            RUBY_PLATFORM.match?(/\A(arm64|aarch64)/) ? 'arm64' : 'amd64')
      end

      # RB2COS and RB2CARCH, as GOOS and GOARCH. What is not there is the one of this machine.
      def self.asked(usual = here.os)
        os, arch = ['RB2COS', 'RB2CARCH'].map { ENV.fetch(it, '') }

        of("#{os.empty? ? usual : os}/#{arch.empty? ? here.arch : arch}")
      end

      def self.of(name)
        return new(*name.split('/')) if RB2C::Machine::TARGETS.include?(name)

        raise Error, "there is no target #{name}. `rb2c tool dist list` shows the ones that there are"
      end

      def self.all = RB2C::Machine::TARGETS.map { of(it) }

      def here? = self == Target.here

      # Docker only has Linux.
      def possible?(docker: false) = os == 'linux' || (here? && !docker)

      # Where a person can make it.
      def machine = os == 'linux' ? 'Linux' : 'a Mac with Apple Silicon'

      def to_s = "#{os}/#{arch}"
    end

    # A Mac with Intel is not one of them: there, Docker makes and runs the file of Linux
    TARGETS = ['darwin/arm64', 'linux/amd64', 'linux/arm64'].freeze
  end
end

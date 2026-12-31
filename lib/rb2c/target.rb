# frozen_string_literal: true

module RB2C
  # The system and the machine that will run the file, with the names of Go: linux/amd64, darwin/arm64.
  Target = Data.define(:os, :arch) do
    def self.here
      new(RUBY_PLATFORM.include?('darwin') ? 'darwin' : RUBY_PLATFORM[/linux|\w+\z/],
          RUBY_PLATFORM.match?(/\A(arm64|aarch64)/) ? 'arm64' : 'amd64')
    end

    # RB2COS and RB2CARCH, as GOOS and GOARCH. What is not there is the one of this machine.
    def self.asked(usual = here.os)
      os, arch = ['RB2COS', 'RB2CARCH'].map { ENV.fetch(it, '') }
      target = new(os.empty? ? usual : os, arch.empty? ? here.arch : arch)
      return target if RB2C::TARGETS.include?(target.to_s)

      raise Error, "there is no target #{target}. `rb2c tool dist list` shows the ones that there are"
    end

    def here? = self == Target.here

    def to_s = "#{os}/#{arch}"
  end

  TARGETS = ['darwin/amd64', 'darwin/arm64', 'linux/amd64', 'linux/arm64'].freeze
end

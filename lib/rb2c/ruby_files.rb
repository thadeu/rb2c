# frozen_string_literal: true

module RB2C
  # The Ruby of the machine, with its library and the gems that are part of it.
  module RubyFiles
    private

    def copy_ruby
      library = "#{@root}/ruby/lib/ruby"

      copy(@ruby[:ruby], "#{@root}/ruby/bin/ruby")
      copy(File.realpath(@ruby[:libruby]), "#{@root}/ruby/lib/#{@ruby[:soname]}") if File.file?(@ruby[:libruby])
      copy(@ruby[:library], "#{library}/#{@ruby[:api]}")
      Dir["#{@root}/ruby/lib/ruby/*/**/*.a"].each { File.delete(it) }

      copy_default_gems("#{library}/gems/#{@ruby[:api]}")
    end

    # Only the gems that are part of Ruby. The others come from the Gemfile.
    def copy_default_gems(default)
      FileUtils.mkdir_p("#{default}/gems")
      copy("#{@ruby[:default]}/specifications/default", "#{default}/specifications/default")

      Dir["#{default}/specifications/default/*.gemspec"].each do |spec|
        gem = "#{@ruby[:default]}/gems/#{File.basename(spec, '.gemspec')}"

        copy(gem, "#{default}/gems/#{File.basename(gem)}") if File.directory?(gem)
      end
    end
  end
end

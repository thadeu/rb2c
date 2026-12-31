# frozen_string_literal: true

module RB2C
  class Packer
    # The Ruby of the machine, with its library and the gems that are part of it.
    module RubyFiles
      private

      # Gives the files that the archive reads where they are.
      def copy_ruby
        library = "#{@root}/ruby/lib/ruby"

        copy(@ruby[:ruby], "#{@root}/ruby/bin/ruby")
        copy(File.realpath(@ruby[:libruby]), "#{@root}/ruby/lib/#{@ruby[:soname]}") if File.file?(@ruby[:libruby])

        files = put_folder(@ruby[:library], "#{library}/#{@ruby[:api]}")
        files += put_folder(Tasks::RACT, "#{@root}/ract") if ract?

        (files + default_gems("#{library}/gems/#{@ruby[:api]}")).to_h
      end

      # Every app can `require 'ract'`. One that has it in its Gemfile has its own version.
      def ract?
        new = (@ruby[:version].split('.').map(&:to_i) <=> [4, 1]) >= 0

        new && Tasks::RACT && @ruby[:gems].none? { it[:gem] == 'ract' }
      end

      # Only the gems that are part of Ruby. The others come from the Gemfile.
      def default_gems(default)
        FileUtils.mkdir_p("#{default}/gems")
        copy("#{@ruby[:default]}/specifications/default", "#{default}/specifications/default")

        Dir["#{default}/specifications/default/*.gemspec"].flat_map do |spec|
          gem = "#{@ruby[:default]}/gems/#{File.basename(spec, '.gemspec')}"

          File.directory?(gem) ? put_folder(gem, "#{default}/gems/#{File.basename(gem)}") : []
        end
      end

      def put_folder(from, to)
        FileUtils.mkdir_p(to)

        Dir.glob('**/*', File::FNM_DOTMATCH, base: from).sort.filter_map do |name|
          put("#{from}/#{name}", "#{to}/#{name}", changes: false) unless name.end_with?('.a')
        end
      end
    end
  end
end

# frozen_string_literal: true

module RB2C
  class Packer
    # The gems of the Gemfile, as they are installed.
    module GemFiles
      # What a gem has for people, for tools, and to compile itself. The licenses stay.
      UNUSED = ['ext/', 'sig/', 'rbi/', 'test/', 'spec/', 'doc/', 'docs/', 'examples/', 'benchmark/', 'README.md',
                'CHANGELOG.md',].freeze

      # With more, they only wait for the disk
      GROUPS = 4

      private

      # The same folders that `gem install` makes, all in one place. Gives the files that the archive reads where they
      # are.
      def copy_gems
        FileUtils.mkdir_p("#{@root}/gems/specifications")

        gems = @ruby[:gems].reject { in_app?(it) }.uniq { gem_folder(it) }
        groups = gems.group_by.with_index { |_, index| index % GROUPS }.values

        wait(groups.map { |group| go { group.flat_map { copy_gem(it) } } }).flatten(1).to_h
      end

      def copy_gem(gem)
        files = put_gem(gem, gem_folder(gem))
        return files if gem[:git]

        copy(gem[:spec], "#{@root}/gems/specifications/#{File.basename(gem[:spec])}")
        extensions(gem)

        files
      end

      def gem_folder(gem)
        return gem[:dir].sub(@app, "#{@root}/app") if gem[:path]

        "#{@root}/gems/#{gem[:git] ? 'bundler/gems' : 'gems'}/#{File.basename(gem[:dir])}"
      end

      # The files of a gem that `--gem` names. A gem of a folder is in the app.
      def gem_code(name)
        gem = @ruby[:gems].find { it[:gem] == name } or raise Error, "--gem #{name}: it is not in the Gemfile"

        Dir["#{gem_folder(gem)}/lib/**/*.rb"]
      end

      # A gem of a folder goes with the app, so the folder has to be inside it.
      def in_app?(gem)
        return false unless gem[:path]
        return true if "#{gem[:dir]}/".start_with?("#{@app}/")

        raise Error, "#{gem[:name]} is in #{gem[:dir]}, outside the app. Move it into the app, or use it from git"
      end

      def extensions(gem)
        return unless File.directory?(gem[:ext])

        target = "#{@root}/gems/extensions/#{@ruby[:platform]}/#{@ruby[:extensions]}/#{File.basename(gem[:ext])}"
        copy(gem[:ext], target)
        FileUtils.rm_f(["#{target}/gem_make.out", "#{target}/mkmf.log"])
      end

      def put_gem(gem, target)
        out = left_out(gem[:dir])
        names = Dir.glob('**/*', File::FNM_DOTMATCH, base: gem[:dir]).sort.reject do |name|
          name.match?(%r{\Aext/.*\.(o|so|bundle|a)\z}) || out.any? { "#{name}/".start_with?(it) }
        end

        names.filter_map { put("#{gem[:dir]}/#{it}", "#{target}/#{it}", changes: @gems.include?(gem[:gem])) }
      end

      # Ruby files never change, except the ones of `--gem`, so the archive reads them where they are. A gem of icons
      # has 45,000 of them, and a copy of each one is most of the time of a build. For those, it gives the name and the
      # place.
      def put(from, to, changes:)
        stat = File.lstat(from)
        return [to.delete_prefix("#{@root}/"), from] if !changes && stat.file? && from.end_with?('.rb')

        stat.directory? ? FileUtils.mkdir_p(to) : FileUtils.copy_entry(from, to, true)

        nil
      end

      # Folders: the libraries that a gem brings for other versions of Ruby and, for a small file, what does not run.
      def left_out(folder)
        others = Dir["#{folder}/lib/**/[0-9].[0-9]"].select do |path|
          File.basename(path) != @ruby[:version][/\A\d+\.\d+/] && Dir["#{path}/*.{so,bundle}"].any?
        end

        [*others.map { "#{it.delete_prefix("#{folder}/")}/" }, *(UNUSED if @trim)]
      end
    end
  end
end

# frozen_string_literal: true

module RB2C
  # The gems of the Gemfile, as they are installed.
  module GemFiles
    # What a gem has for people, for tools, and to compile itself. The licenses stay.
    UNUSED = ['ext', 'sig', 'rbi', 'test', 'spec', 'doc', 'docs', 'examples', 'benchmark', 'README.md',
              'CHANGELOG.md',].freeze

    private

    # The same folders that `gem install` makes, all in one place.
    def copy_gems
      FileUtils.mkdir_p("#{@root}/gems/specifications")

      @ruby[:gems].each do |gem|
        next if in_app?(gem)

        target = gem_folder(gem)
        next if File.exist?(target)

        copy(gem[:dir], target)
        clean(target)
        next if gem[:git]

        copy(gem[:spec], "#{@root}/gems/specifications/#{File.basename(gem[:spec])}")
        extensions(gem)
      end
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
      return true if !@web || gem[:dir].start_with?("#{@app}/")

      raise Error, "#{gem[:name]} is in #{gem[:dir]}, outside the app. Move it into the app, or use it from git"
    end

    def extensions(gem)
      return unless File.directory?(gem[:ext])

      target = "#{@root}/gems/extensions/#{@ruby[:platform]}/#{@ruby[:extensions]}/#{File.basename(gem[:ext])}"
      copy(gem[:ext], target)
      FileUtils.rm_f(["#{target}/gem_make.out", "#{target}/mkmf.log"])
    end

    # What the compiler left, and the libraries that a gem brings for other versions of Ruby.
    def clean(folder)
      FileUtils.rm_f(Dir["#{folder}/ext/**/*.{o,so,bundle,a}"])
      FileUtils.rm_rf(UNUSED.map { "#{folder}/#{it}" }) if @trim

      Dir["#{folder}/lib/**/[0-9].[0-9]"].each do |path|
        other = File.basename(path) != @ruby[:version][/\A\d+\.\d+/]
        FileUtils.rm_rf(path) if other && Dir["#{path}/*.{so,bundle}"].any?
      end
    end
  end
end

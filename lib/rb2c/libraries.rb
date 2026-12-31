# frozen_string_literal: true

module RB2C
  # The libraries of the system that a pack takes with it. Then the machine can have another libc, or none.
  module Libraries
    private

    def own_files
      Dir.glob(["#{@root}/ruby/bin/ruby", "#{@root}/**/*.so{,.*}"], File::FNM_DOTMATCH).select { File.file?(it) }
    end

    # Each library that the .so files need, with the libc and its loader.
    def copy_libraries
      FileUtils.mkdir_p("#{@root}/lib")
      own = own_files
      asked = @libraries.map { find_library(it) }

      own.each_slice(50) { |list| system('strip', '--strip-unneeded', *list, err: File::NULL) }

      [*own, *asked].each_slice(50).flat_map { needed(it) }.concat(asked).uniq.each do |path|
        target = "#{@root}/lib/#{File.basename(path)}"

        FileUtils.cp(File.realpath(path), target) unless File.exist?(target) || path.start_with?(@root)
      end

      name_loader
    end

    def name_loader
      loader = Dir["#{@root}/lib/ld-linux*"].first or raise Error, 'only Linux with glibc can make a pack'
      File.rename(loader, "#{@root}/lib/ld.so")
      File.symlink('ld.so', loader)
    end

    # ldd fails for a file of another libc or machine, which a gem can also bring. Those are not for us.
    def needed(files)
      output, = Open3.capture2e(outside.merge('LD_LIBRARY_PATH' => "#{@root}/ruby/lib"), 'ldd', *files)

      output.scan(%r{(?:=>\s+|^\s+)(/\S+)\s+\(0x}).flatten.uniq
    end

    def find_library(name)
      line = run('ldconfig', '-p').lines.find { it.strip.start_with?("#{name} ") }
      raise Error, "there is no library #{name} here. Install it first" unless line

      line[/=> (\S+)/, 1]
    end
  end
end

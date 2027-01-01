# frozen_string_literal: true

require 'rb2c/packer/mach_o'

module RB2C
  class Packer
    # What a pack of macOS takes from the system, and how it becomes one file. Linux has the same methods.
    module Mac
      # Every Mac has these, and no other can come with the pack.
      OF_APPLE = ['/usr/lib/', '/System/'].freeze
      OURS = '@executable_path/../lib'

      private

      # The libraries of Homebrew, and the ones that they need, go to the folder of libruby.
      def copy_libraries
        FileUtils.rm_rf(Dir["#{@root}/**/*.dSYM"])

        @taken = {}
        own = Dir.glob("#{@root}/**/*", File::FNM_DOTMATCH).select { MachO.file?(it) }
        changed = own.select { renamed?(it, it) }
        @libraries.each { take(find_library(it)) }

        # A changed file needs a new signature, or the system does not run it
        [*changed, *@taken.values].each_slice(200) { run('codesign', '-f', '-s', '-', *it) }
      end

      # from: where the file was, because a name can start there.
      def renamed?(file, from)
        program = MachO.new(file)
        @oldest = [@oldest, program.oldest].compact.max_by { Gem::Version.new(it) }

        names = program.needs.map(&:text).uniq.filter_map { |name| new_name(name, from, program.folders) }.to_h
        program.rename(names) if names.any?

        names.any?
      end

      def new_name(name, from, folders)
        return if name.start_with?(*OF_APPLE, OURS)
        return if name.start_with?('@') && from.start_with?(@root)

        base = File.basename(name)
        return [name, "#{OURS}/#{base}"] if File.exist?("#{@root}/ruby/lib/#{base}")

        path = place(name, from, folders)
        raise Error, "#{from} needs #{name}, and it is not here" unless path

        take(path, base)
        [name, "#{OURS}/#{base}"]
      end

      def place(name, from, folders)
        here = File.dirname(File.realpath(from))
        names = name.start_with?('@rpath/') ? folders.map { name.sub('@rpath', it) } : [name]

        names.map { it.sub('@loader_path', here) }.find { File.file?(it) }
      end

      def take(path, base = File.basename(path))
        target = "#{@root}/ruby/lib/#{base}"
        return if File.exist?(target)

        FileUtils.cp(File.realpath(path), target)
        File.chmod(0o755, target)
        @taken[path] = target
        renamed?(target, path)
      end

      def find_library(name)
        folders = [ENV.fetch('HOMEBREW_PREFIX', '/opt/homebrew'), '/usr/local'].map { "#{it}/lib" }
        path = folders.map { "#{it}/#{name}" }.find { File.file?(it) }
        return path if path

        raise Error, "there is no library #{name} in #{folders.join(' or ')}. The name is as in libvips.42.dylib"
      end

      # A gem that opens a library by its name also looks here.
      def system_env
        list = { 'LANG?' => 'en_US.UTF-8', 'SSL_CERT_FILE?' => '/etc/ssl/cert.pem' }
        list['DYLD_FALLBACK_LIBRARY_PATH:'] = '$ROOT/ruby/lib' if @libraries.any?

        list
      end

      def copy_system = nil

      # The pack is a part of the program, and not at its end, so the signature is for all of it.
      def join(output)
        work = File.dirname(@root)
        press = ['compression_tool', '-encode', '-a', 'lzma'] if @trim
        Archive.new(@root, press:, others: @in_place).write("#{work}/pack", name: File.basename(output))
        # The linker signs by itself only for Apple Silicon
        cc("#{work}/launcher.o", '-lz', '-lcompression', '-o', "#{output}#{Archive::UNREADY}",
           '-sectcreate', '__RB2C', '__pack', "#{work}/pack", '-Wl,-adhoc_codesign')

        File.rename("#{output}#{Archive::UNREADY}", output)
      end

      def make_launcher
        work = File.dirname(@root)
        cc('-O2', '-DRB2C_XZ', '-c', "#{__dir__}/launcher.c", '-o', "#{work}/launcher.o")
        cc("#{work}/launcher.o", '-lz', '-lcompression', '-o', "#{work}/launcher")

        "#{work}/launcher"
      end
    end
  end
end

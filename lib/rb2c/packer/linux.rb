# frozen_string_literal: true

module RB2C
  class Packer
    # What a pack of Linux takes from the system: its libraries, so the machine can have another libc, or none. The
    # module Mac has the same methods.
    module Linux
      ZONES = '/usr/share/zoneinfo'
      CERTIFICATES = '/etc/ssl/certs/ca-certificates.crt'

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

      def system_env
        list = { 'LANG?' => 'C.UTF-8' }
        list['SSL_CERT_FILE?'] = '$ROOT/share/certificates.crt' if File.file?("#{@root}/share/certificates.crt")

        list
      end

      def copy_system
        copy(CERTIFICATES, "#{@root}/share/certificates.crt") if File.file?(CERTIFICATES)

        # Only TZInfo reads the zones
        return unless @ruby[:gems].any? { it[:gem] == 'tzinfo' } && File.directory?(ZONES)

        copy(ZONES, "#{@root}/share/zoneinfo")
        FileUtils.rm_rf(["#{@root}/share/zoneinfo/right", "#{@root}/share/zoneinfo/posix"])
      end

      def join(output)
        press = ['xz', '-6', '-c'] if @trim
        Archive.new(@root, press:, others: @in_place).write(output, launcher: @launcher, name: File.basename(output))
      end

      # When rb2c is itself a pack, it has one: its `ruby`. Then the machine needs no compiler for it.
      def make_launcher
        ready = "#{ENV.fetch('RB2C_ROOT', nil)}/bin/ruby"
        return ready if File.file?(ready)

        "#{File.dirname(@root)}/launcher".tap do |path|
          base = ['-O2', '-static', '-s', "#{__dir__}/launcher.c", '-o', path]
          cc(*base, '-DRB2C_XZ', '-lz', '-llzma')
        rescue Error
          # Without the files of liblzma, only --trim is not possible
          raise if @trim

          cc(*base, '-lz')
        end
      end
    end
  end
end

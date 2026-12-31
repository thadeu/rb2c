# frozen_string_literal: true

require 'digest'
require 'etc'
require 'open3'
require 'rb2c/error'
require 'zlib'

module RB2C
  class Packer
    # Writes the files of a folder in the format that launcher.c reads, in gzip, or in xz with the program `press`.
    class Archive
      PART = 4 * 1024 * 1024
      TRAILER = 'a32a64Q<Q<Q<a8'
      MAGIC = 'RB2CPACK'
      # The end of the name of a file that is not ready
      UNREADY = '.rb2c-part'
      XZ = 1

      # others: files that are not in the folder: their name in the archive, and where they are.
      def initialize(folder, press: nil, others: {})
        @folder = folder
        @others = others
        @press = press
        # For gzip, more than 4 threads wait for the reader. For xz, two processors stay for the person
        @threads = press ? (Etc.nprocessors - 2).clamp(4, 12) : 4
      end

      def self.pack?(path)
        size = File.size(path)
        return false if size <= MAGIC.size
        return true if File.binread(path, MAGIC.size, size - MAGIC.size) == MAGIC

        # On a Mac, the pack is a part of the program, which has a name for it
        start = File.binread(path, 16_384)
        start.start_with?("\xCF\xFA\xED\xFE".b) && start.include?("__RB2C\0".b)
      end

      # The launcher, the files, and the trailer that says where they are.
      def write(output, name:, launcher: nil)
        digest = Digest::SHA256.new
        start = launcher ? File.size(launcher) : 0
        size = 0

        File.open("#{output}#{UNREADY}", 'wb', 0o755) do |file|
          IO.copy_stream(launcher, file) if launcher

          parts do |part|
            digest << part
            size += file.write(part)
          end

          what = @press ? XZ : 0
          file.write([digest.hexdigest[0, 32], name, start, size, what, MAGIC].pack(TRAILER))
        end

        File.rename("#{output}#{UNREADY}", output)
      end

      private

      # Each part is its own gzip, so many threads can work at the same time: zlib works without the lock of Ruby.
      def parts(&)
        waiting = []

        raw do |text|
          waiting << Thread.new { small(text) }
          yield waiting.shift.value if waiting.size >= @threads
        end

        waiting.each { yield it.value }
      end

      def small(text)
        return Zlib.gzip(text, level: 6) unless @press

        output, status = Open3.capture2(*@press, stdin_data: text, binmode: true)
        raise Error, "#{@press.first} failed" unless status.success?

        output
      rescue Errno::ENOENT
        raise Error, "--trim needs `#{@press.first}`, and it is not here"
      end

      def raw
        buffer = String.new(capacity: PART * 2)

        items do |head, path|
          buffer << head
          next unless path

          File.open(path, 'rb') do |file|
            # `read` takes memory for all that it can get, also for a small file
            room = file.size.clamp(1, PART)

            while (text = file.read(room))
              buffer << text
              next if buffer.bytesize < PART

              yield buffer
              buffer = String.new(capacity: PART * 2)
            end
          end
        end

        yield buffer << ['e'.ord, 0, 0].pack('L<3')
      end

      # Sorted, so the same files give the same id.
      def items(&)
        (Dir.glob('**/*', File::FNM_DOTMATCH, base: @folder) + @others.keys).sort.each do |name|
          item(name, @others[name] || "#{@folder}/#{name}", &) unless name == '.' || name.end_with?('/.')
        end
      end

      def item(name, path)
        stat = File.lstat(path)

        if stat.symlink? then yield head('l', 0, name, File.readlink(path)), nil
        elsif stat.directory? then yield head('d', 0, name, ''), nil
        elsif stat.file? then yield head('f', stat.executable? ? 0o755 : 0o644, name, nil, stat.size), path
        end
      end

      def head(type, mode, name, text, size = text.bytesize)
        [type.ord, mode, name.bytesize, size].pack('L<3Q<') + name.b + text.to_s.b
      end
    end
  end
end

# frozen_string_literal: true

require 'digest'
require 'zlib'

module RB2C
  # Writes the files of a folder in the format that launcher.c reads, in gzip.
  class Archive
    PART = 4 * 1024 * 1024
    TRAILER = 'a32a64Q<Q<Q<a8'
    MAGIC = 'RB2CPACK'

    def initialize(folder)
      @folder = folder
    end

    def self.pack?(path)
      size = File.size(path)

      size > MAGIC.size && File.binread(path, MAGIC.size, size - MAGIC.size) == MAGIC
    end

    # The launcher, the files, and the trailer that says where they are.
    def write(output, launcher:, name:, web:)
      digest = Digest::SHA256.new
      start = File.size(launcher)
      size = 0

      File.open("#{output}.part", 'wb', 0o755) do |file|
        IO.copy_stream(launcher, file)

        parts do |part|
          digest << part
          size += file.write(part)
        end

        file.write([digest.hexdigest[0, 32], name, start, size, web ? 1 : 0, MAGIC].pack(TRAILER))
      end

      File.rename("#{output}.part", output)
    end

    private

    # Each part is its own gzip, so 4 threads can work at the same time: zlib works without the lock of Ruby.
    def parts(&)
      waiting = []

      raw do |text|
        waiting << Thread.new { Zlib.gzip(text, level: 6) }
        yield waiting.shift.value if waiting.size >= 4
      end

      waiting.each { yield it.value }
    end

    def raw
      buffer = String.new(capacity: PART * 2)

      items do |head, path|
        buffer << head
        next unless path

        File.open(path, 'rb') do |file|
          while (text = file.read(PART))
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
      Dir.glob('**/*', File::FNM_DOTMATCH, base: @folder).sort.each do |name|
        item(name, "#{@folder}/#{name}", &) unless name == '.' || name.end_with?('/.')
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

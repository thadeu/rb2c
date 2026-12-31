# frozen_string_literal: true

require 'digest'
require 'open3'
require 'zlib'

module RB2C
  # Writes the files of a folder in the format that launcher.c reads, in gzip, or in xz with the program `press`.
  class Archive
    PART = 4 * 1024 * 1024
    TRAILER = 'a32a64Q<Q<Q<a8'
    MAGIC = 'RB2CPACK'
    WEB = 1
    # The end of the name of a file that is not ready
    UNREADY = '.rb2c-part'
    XZ = 2

    def initialize(folder, press: nil)
      @folder = folder
      @press = press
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
    def write(output, name:, web:, launcher: nil)
      digest = Digest::SHA256.new
      start = launcher ? File.size(launcher) : 0
      size = 0

      File.open("#{output}#{UNREADY}", 'wb', 0o755) do |file|
        IO.copy_stream(launcher, file) if launcher

        parts do |part|
          digest << part
          size += file.write(part)
        end

        what = (web ? WEB : 0) | (@press ? XZ : 0)
        file.write([digest.hexdigest[0, 32], name, start, size, what, MAGIC].pack(TRAILER))
      end

      File.rename("#{output}#{UNREADY}", output)
    end

    private

    # Each part is its own gzip, so 4 threads can work at the same time: zlib works without the lock of Ruby.
    def parts(&)
      waiting = []

      raw do |text|
        waiting << Thread.new { small(text) }
        yield waiting.shift.value if waiting.size >= 4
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

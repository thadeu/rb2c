# frozen_string_literal: true

require 'rb2c/error'

module RB2C
  class Packer
    # What a program or a library of macOS says at its start: the libraries that it needs, and the macOS that it was
    # made for. install_name_tool also changes the names, but it starts once for each file, and an app has hundreds.
    class MachO
      THIN = 0xFEEDFACF
      FAT = 0xCAFEBABE
      NEEDS = [0xC, 0x80000018, 0x8000001F].freeze
      FOLDER = 0x8000001C
      SYSTEM = 0x32

      Name = Data.define(:text, :at, :room)

      # needs: a Name for each library. folders: where `@rpath` looks.
      attr_reader :needs, :folders, :oldest

      def self.file?(path)
        File.file?(path) && !File.symlink?(path) && [THIN, FAT].intersect?(File.binread(path, 4).to_s.unpack('L<L>'))
      end

      def initialize(path)
        @path = path
        @needs = []
        @folders = []

        File.open(path, 'rb') { |file| starts(file).each { read(file, it) } }
      end

      # The new name takes the place of the old one, when there is room for it.
      def rename(names)
        File.chmod(File.stat(@path).mode | 0o200, @path)

        File.open(@path, 'r+b') do |file|
          @needs.each do |need|
            new = names[need.text] or next

            next outside(need.text, new) if new.bytesize >= need.room

            file.seek(need.at)
            file.write(new.ljust(need.room, "\0"))
          end
        end
      end

      private

      def outside(old, new)
        return if system('install_name_tool', '-change', old, new, @path, err: File::NULL)

        raise Error, "there is no room for #{new} in #{@path}"
      end

      # A file for two machines has one part for each.
      def starts(file)
        kind, count = file.read(8).unpack('L>2')
        return [0] unless kind == FAT

        Array.new(count) { file.read(20).unpack('L>5')[2] }
      end

      def read(file, start)
        file.seek(start)
        head = file.read(32).unpack('L<8')
        return unless head.first == THIN

        text = file.read(head[5])
        place = 0

        head[4].times do
          kind, size = text[place, 8].unpack('L<2')
          command(kind, text[place, size], start + 32 + place)
          place += size
        end
      end

      def command(kind, text, at)
        case kind
        when *NEEDS then @needs << name(text, at)
        when FOLDER then @folders << name(text, at).text
        when SYSTEM then @oldest = text[12, 4].unpack1('L<').then { "#{it >> 16}.#{(it >> 8) & 255}" }
        end
      end

      def name(text, at)
        from = text[8, 4].unpack1('L<')

        Name.new(text[from..].unpack1('Z*'), at + from, text.bytesize - from)
      end
    end
  end
end

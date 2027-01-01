# frozen_string_literal: true

# Makes docs/assets/rb2c.mp4 and docs/assets/rb2c.gif: ruby bench/video/make.rb
# With `logo`, it makes the icon and the logo, icon.svg, icon.png, logo.svg and logo.png: ruby bench/video/make.rb logo
# With `flow`, it makes how a build works, flow.png: ruby bench/video/make.rb flow
# With a time in seconds, it only draws that picture: ruby bench/video/make.rb 12.5 picture.png
#
# It needs rsvg-convert and ffmpeg. The numbers are in numbers.rb.

require 'fileutils'
require 'tmpdir'
require_relative '../option/option'
require_relative 'shapes'
require_relative 'numbers'
require_relative 'story'
require_relative 'race'
require_relative 'box'
require_relative 'flow'
require_relative 'ending'
require_relative 'music'

# All the scenes, one after the other.
class Video
  include Shapes

  FRAMES = 30
  SCENES = [Story::Question, Story::Calculation, Story::Weight, Race, Ending::Result, Ending::Command, Ending::Logo].freeze
  ASSETS = File.expand_path('../../docs/assets', __dir__)

  def initialize = @scenes = SCENES.map(&:new)

  def length = SCENES.sum { it::LENGTH }

  def frame(time)
    scene, time = at(time)
    place = @scenes.index(scene)
    level = [grow(time, 0, 0.3), scene == @scenes.last ? 1 : grow(scene.class::LENGTH - time, 0, 0.2)].min

    %(<svg xmlns="http://www.w3.org/2000/svg" width="1920" height="1080" viewBox="0 0 #{WIDTH} #{HEIGHT}">) +
      %(#{page(place, time)}#{show(level, place.odd? ? white(scene.draw(time)) : scene.draw(time))}</svg>)
  end

  # Dark and white take turns, and the new one comes over the one before.
  def page(place, time)
    now, before = place.odd? ? [WHITE, DARK] : [DARK, WHITE]
    before = now if place.zero?

    %(<rect width="100%" height="100%" fill="#{before}"/>) +
      show(grow(time, 0, 0.35), %(<rect width="100%" height="100%" fill="#{now}"/>))
  end

  def white(drawing) = drawing.gsub(/#\h{6}/) { ON_WHITE.fetch(it, it) }

  # The scene of this moment, and how long it is there.
  def at(time)
    start = 0

    @scenes.each do |scene|
      return [scene, time - start] if time < start + scene.class::LENGTH

      start += scene.class::LENGTH
    end

    [@scenes.last, time - start + @scenes.last.class::LENGTH]
  end

  # The icon, and the icon with the name.
  def logo
    File.write("#{ASSETS}/icon.svg", Box.picture)
    letters("#{ASSETS}/logo.svg", Ending::Logo.new.picture)

    { 'icon' => 1120, 'logo' => 1680 }.each do |name, wide|
      system('rsvg-convert', '-w', wide.to_s, "#{ASSETS}/#{name}.svg", '-o', "#{ASSETS}/#{name}.png", exception: true)
    end
  end

  # How a build works, for the README.
  def flow
    Dir.mktmpdir do |folder|
      File.write("#{folder}/flow.svg", Flow.new.picture)
      system('rsvg-convert', '-w', '2400', "#{folder}/flow.svg", '-o', "#{ASSETS}/flow.png", exception: true)
    end
  end

  def make
    FileUtils.mkdir_p(ASSETS)

    Dir.mktmpdir do |folder|
      files = Array.new((length * FRAMES).to_i) do |index|
        format("#{folder}/%05d.svg", index).tap { File.write(it, frame(index.fdiv(FRAMES))) }
      end

      Music.new.write("#{folder}/music.wav")
      pictures(files)
      join(folder)
    end
  end

  private

  # First with letters, and then with their shapes, so that nobody needs the font.
  def letters(file, picture)
    File.write("#{file}.tmp", picture)
    system('rsvg-convert', '-f', 'svg', "#{file}.tmp", '-o', file, exception: true)
  ensure
    File.delete("#{file}.tmp")
  end

  # Four at a time
  def pictures(files)
    files.each_slice((files.size / 4.0).ceil).map do |part|
      Thread.new { part.each { |file| system('rsvg-convert', file, '-o', file.sub('.svg', '.png'), exception: true) } }
    end.each(&:join)
  end

  def join(folder)
    frames = ['-framerate', FRAMES.to_s, '-i', "#{folder}/%05d.png"]
    small = 'fps=15,scale=960:-1:flags=lanczos,split[a][b];[a]palettegen=max_colors=64:stats_mode=full[p];' \
            '[b][p]paletteuse=dither=none:diff_mode=rectangle'

    run = ['ffmpeg', '-y', '-v', 'error', *frames]
    system(*run, '-i', "#{folder}/music.wav", '-c:v', 'libx264', '-pix_fmt', 'yuv420p', '-crf', '18',
           '-af', 'volume=-1.5dB', '-c:a', 'aac', '-ar', '48000', '-b:a', '192k', '-shortest',
           '-movflags', '+faststart', "#{ASSETS}/rb2c.mp4", exception: true)
    system(*run, '-vf', small, "#{ASSETS}/rb2c.gif", exception: true)
  end
end

video = Video.new

if ARGV == ['logo']
  video.logo
elsif ARGV == ['flow']
  video.flow
elsif ARGV.any?
  File.write("#{ARGV[1]}.svg", video.frame(Float(ARGV[0])))
  system('rsvg-convert', "#{ARGV[1]}.svg", '-o', ARGV[1], exception: true)
  File.delete("#{ARGV[1]}.svg")
else
  video.make

  ['rb2c.mp4', 'rb2c.gif'].each do |name|
    puts format('%<name>s: %<size>.1f MB', name:, size: File.size("#{Video::ASSETS}/#{name}") / 1e6)
  end
end

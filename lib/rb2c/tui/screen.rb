# frozen_string_literal: true

module RB2C
  module TUI
    # Colors, and the ball that turns while something runs. Only for a person: a file or another program gets plain
    # text.
    module Screen
      BALL = ['◐', '◓', '◑', '◒'].freeze
      COLORS = { bold: 1, green: 32, yellow: 33, cyan: 36, gray: 90 }.freeze
      CLEAR = "\r\e[K"

      class << self
        # What this thread does now. A step changes it.
        def text=(text)
          Thread.current.thread_variable_set(:rb2c_step, text)
        end

        def color?(io) = io.tty? && !ENV.key?('NO_COLOR') && ENV['TERM'] != 'dumb'

        def paint(text, color, io = $stdout) = color?(io) ? "\e[#{COLORS.fetch(color)}m#{text}\e[0m" : text

        # The line that says that all is well.
        def done(text) = color?($stdout) ? "#{paint('✓', :green)} #{text}" : text

        def spin(text, show: true)
          self.text = text
          return yield unless show && color?($stderr)

          begin
            owner = Thread.current
            ball = Thread.new { turn(owner) }
            yield
          ensure
            ball.kill.join
            $stderr.print CLEAR
          end
        end

        private

        def turn(owner)
          start = now

          BALL.cycle do |one|
            text = owner.thread_variable_get(:rb2c_step)
            $stderr.print "#{CLEAR}#{paint(one, :yellow, $stderr)} #{text} #{paint(clock(now - start), :gray, $stderr)}"
            sleep 0.1
          end
        end

        # The time from the start, of all the steps.
        def clock(seconds)
          return format('%.1fs', seconds) if seconds < 60

          minutes, rest = seconds.to_i.divmod(60)
          "#{minutes}m#{rest.to_s.rjust(2, '0')}s"
        end

        def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      end
    end
  end
end

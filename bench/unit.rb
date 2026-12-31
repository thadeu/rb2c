# frozen_string_literal: true

# A time with the unit that fits: 12.3 ms, 412 µs, 95 ns.
module Unit
  def self.time(milliseconds)
    return format('%.1f ms', milliseconds) if milliseconds >= 1

    micro = milliseconds * 1000
    return format('%.0f ns', micro * 1000) if micro < 1

    format(micro < 10 ? '%.1f µs' : '%.0f µs', micro)
  end
end

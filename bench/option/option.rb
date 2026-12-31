# frozen_string_literal: true

# The price of a call option, by Monte Carlo: many possible years of a stock, day by day, and the mean of what each one
# pays.
module Option
  START = 100.0
  STRIKE = 105.0
  DAYS = 252
  DRIFT = 0.0002
  RISK = 0.0126
  PIECES = 16

  # What `count` possible years pay, all together. Twelve random numbers, minus 6, are close to a normal one.
  def self.paths(seed, count)
    total = 0.0

    count.times do
      price = START

      DAYS.times do
        noise = -6.0

        12.times do
          seed = seed * 16_807 % 2_147_483_647
          noise += seed / 2_147_483_647.0
        end

        price += price * (DRIFT + (RISK * noise))
      end

      total += price - STRIKE if price > STRIKE
    end

    total
  end

  def self.seed(piece) = (piece * 7_919) + 1

  # The pieces are added in the same order, so the answer does not depend on who finished first.
  def self.show(totals, count) = format('%.12f', totals.reduce(0.0) { |sum, one| sum + one } / (PIECES * count))
end

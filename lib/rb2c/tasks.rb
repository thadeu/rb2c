# frozen_string_literal: true

module RB2C
  # Work at the same time, with the `go` of Ract. The block runs in a Ractor and sees a frozen copy of the object, so it
  # gives back what it made, and changes nothing outside.
  module Tasks
    # Ract needs Ruby 4.1. With the Ruby 4.0 of an image, rb2c itself runs there, and a Thread does the same work.
    NEW = (RUBY_VERSION.split('.').map(&:to_i) <=> [4, 1]) >= 0
    require 'ract' if NEW

    # The folder to require Ract from. Every file of rb2c has it too.
    RACT = (File.dirname(Ract.method(:go).source_location.first).freeze if NEW)

    private

    # Who waits gets the error, so it is not printed here too.
    def go(&)
      Thread.report_on_exception = false

      NEW ? Ract.go(&) : Thread.new(&)
    end

    # Gives the values of the tasks, in order. All of the work ends before an error goes up, because then its folder
    # goes away.
    def wait(tasks)
      errors = []
      values = tasks.map { value_of(it, errors) }
      raise errors.first if errors.any?

      values
    end

    def value_of(task, errors)
      task.value
    rescue StandardError => e
      errors << e

      nil
    end
  end
end

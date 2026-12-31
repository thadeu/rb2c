# frozen_string_literal: true

require 'rb2c/machine/target'
require 'rb2c/tui/screen'

module RB2C
  module Machine
    # `rb2c build --platform`: one file for each system, at the same time. Each build waits for other programs, so a
    # Thread is enough.
    class Platforms
      # names: as linux/amd64, or `all`, which is all that this machine can make.
      def initialize(names, docker: false)
        all = Target.all
        possible = all.select { it.possible?(docker:) }

        @targets = names.flat_map { it == 'all' ? possible : [Target.of(it)] }.uniq
        @missing = names.include?('all') ? all - @targets : []
      end

      # The block gives the build of a target and its options, and starts nothing. So what cannot work stops before.
      def build(options, args, loud: false)
        jobs = @targets.map { |target| yield target, options.merge(output: name(target, options, args)) }
        jobs = @targets.zip(jobs)
        results = loud ? jobs.map { attempt(*it) } : together(jobs)

        results.grep(String).each { puts it }
        $stdout.flush
        @missing.each { warn "not made: #{it} needs #{it.machine}" }

        wrong = results.grep(Error)
        raise Error, wrong.map(&:message).join("\n") if wrong.any?
      end

      private

      # The system is always in the name, or one file would take the place of another.
      def name(target, options, args)
        usual = File.basename(File.expand_path(args.first || '.'), '.rb')
        asked = options[:output] || args[1] || usual
        asked = File.join(asked, usual) if asked.end_with?('/') || (options[:output] && File.directory?(asked))

        "#{asked}-#{target.os}-#{target.arch}"
      end

      def together(jobs)
        TUI::Screen.spin(@targets.join(', ')) { jobs.map { |job| Thread.new { attempt(*job) } }.map(&:value) }
      end

      # One that fails does not stop the others.
      def attempt(target, job)
        job.call
      rescue Error, SystemCallError => e
        Error.new("#{target}: #{e.message}")
      end
    end
  end
end

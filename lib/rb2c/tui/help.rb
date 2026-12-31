# frozen_string_literal: true

require 'rb2c/tui/screen'
require 'rb2c/version'

module RB2C
  module TUI
    # What `rb2c help` says. No line is wider than 80 characters.
    module Help
      MAIN = <<~TEXT.freeze
        rb2c #{VERSION}: your Ruby with the speed of C, and your app in one file.

        Usage: rb2c <command> [options]

        Commands:
          build     Make one file from a Ruby file, and all that it brings
          run       Run a script or an app with its methods in C
          test      Run your tests with the methods in C
          check     Show which methods go to C, and why the others do not
          audit     Find what should not go in, such as secrets

        More:
          ext       Make a C extension, and no file
          c         Print the C
          env       Print the variables
          tool      Print the systems that it can build for: rb2c tool dist list
          version   Print the version

        Examples:
          rb2c build                               the main.rb of this folder
          rb2c build -o api apps/api/cmd/main.rb   another file, with another name
          RB2COS=linux RB2CARCH=amd64 rb2c build   for another machine

        `rb2c help build` shows the options of a command.
      TEXT

      COMMANDS = {
        'build' => <<~TEXT,
          Make one file, that runs on a machine without Ruby.

          Usage: rb2c build [folder or script] [options]

          It runs the file that you name, from any folder, or the main.rb of a
          folder. The first Gemfile above it says where the app begins, and then
          all of the app goes in.

          An app without a main.rb is built too. Then you say what to run:

            ./shop bin/rails server

          Options:
            -o, --output FILE   The name of the file
            --trim              A smaller file. The build takes longer
            --docker            Use the Ruby of Docker, and make a file for Linux
            --platform LIST     A file for each one: all, or linux/amd64,linux/arm64
            -v, --verbose       Show each step, and what is inside
            -x                  Show each command that it runs

          For an app:
            --env KEY=VALUE     A variable, for when the machine has none
            --gem NAME          A gem that also goes to C
            --lib NAME          A library that a gem opens by itself

          For a script on Linux:
            --static            Start faster, with no gems, OpenSSL and YAML

          Variables, as GOOS, GOARCH, GOFLAGS and GOMAXPROCS:
            RB2COS, RB2CARCH    The machine that the file is for
            RB2CFLAGS           Options for each build
            RB2CMAXPROCS        For the file: how many Ractors run at the same time
            RB2C_ENV            For the file: another file with variables, as .env.
                                Without a main.rb: ./shop --env .env COMMAND

          Examples:
            rb2c build -o shop --trim main.rb
            rb2c build -o dist/shop --platform all
        TEXT

        'run' => <<~TEXT,
          Run a script or an app with its methods in C. It makes no file.

          Usage: rb2c run [options] [folder or script] [arguments]

          It uses your Ruby and your gems, so it starts at once. What comes last
          is for the program. Without a main.rb, it is the command to run.

          Options:
            --gem NAME          A gem that also goes to C
            --env FILE          The variables of a file, such as .env
            --env KEY=VALUE     A variable, for when you have none

          Examples:
            rb2c run main.rb one two
            rb2c run . bin/rails console
        TEXT

        'test' => <<~TEXT,
          Run your tests with the methods in C, to see that nothing changes.

          Usage: rb2c test [arguments]

          It runs RSpec when there is a folder `spec`, and if not the tests of
          `test`. The arguments are for them. Your files do not change.

          Examples:
            rb2c test
            rb2c test spec/price_spec.rb
        TEXT

        'check' => <<~TEXT,
          Show which methods go to C, and why the others stay in Ruby.

          Usage: rb2c check [folders or files] [options]

          Options:
            --all               Show each method, also when there are many

          Examples:
            rb2c check
            rb2c check lib/price.rb
        TEXT

        'audit' => <<~TEXT,
          Find what should not go in the file: secrets, tests, a database.

          Usage: rb2c audit [folder] [options]

          Options:
            --fix               Write what stays out in .rb2cignore

          The first `build`, `check` or `audit` of an app does the --fix by itself.
        TEXT

        'ext' => <<~TEXT,
          Make a C extension for the Ruby that you have.

          Usage: rb2c ext <script> <folder>

          Example:
            rb2c ext app.rb out && ruby out/main.rb
        TEXT

        'c' => "Print the C of some files.\n\nUsage: rb2c c <files>\n",
        'env' => "Print the variables, as `go env`.\n\nUsage: rb2c env [names]\n",
        'tool' => "Print the systems that it can build for.\n\nUsage: rb2c tool dist list\n",
      }.freeze

      def self.of(command)
        text = COMMANDS.fetch(command, MAIN)
        return text unless Screen.color?($stdout)

        text.gsub(/^([A-Z][^.\n]*:)(?=$| rb2c)/) { Screen.paint(it, :bold) }
            .gsub(/^  (?!rb2c|RB2COS=)\S.*?(?=  )/) { Screen.paint(it, :cyan) }
      end
    end
  end
end

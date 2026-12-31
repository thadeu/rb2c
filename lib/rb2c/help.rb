# frozen_string_literal: true

require 'rb2c/screen'
require 'rb2c/version'

module RB2C
  # What `rb2c help` says. No line is wider than 80 characters.
  module Help
    MAIN = <<~TEXT.freeze
      rb2c #{VERSION}: your Ruby with the speed of C, and your app in one file.

      Usage: rb2c <command> [options]

      Commands:
        build     Make one file from this folder, or from a script
        run       Build a script, run it, and leave nothing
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
        rb2c build                               this folder, for this machine
        rb2c build main.rb -o shop               a script, with another name
        RB2COS=linux RB2CARCH=amd64 rb2c build   for another machine

      `rb2c help build` shows the options of a command.
    TEXT

    COMMANDS = {
      'build' => <<~TEXT,
        Make one file, that runs on a machine without Ruby.

        Usage: rb2c build [folder or script] [options]

        With no name, it takes this folder: a Rails app, main.rb, app.rb, or the
        only script that is there.

        Options:
          -o, --output FILE   The name of the file
          --trim              A smaller file. The build takes longer
          --docker            Use the Ruby of Docker, and make a file for Linux
          --platform LIST     A file for each one: all, or linux/amd64,linux/arm64
          -v, --verbose       Show each step, and what is inside
          -x                  Show each command that it runs

        For an app:
          --command TEXT      What it runs, instead of bin/rails server
          --keep FOLDER       A folder that the app writes, as public/uploads
          --env KEY=VALUE     A variable, for when the machine has none
          --gem NAME          A gem that also goes to C
          --lib NAME          A library that a gem opens by itself

        For a script on Linux:
          --static            Start faster, with no gems, OpenSSL and YAML

        Variables, as GOOS, GOARCH, GOFLAGS and GOMAXPROCS:
          RB2COS, RB2CARCH    The machine that the file is for
          RB2CFLAGS           Options for each build
          RB2CMAXPROCS        For the file: how many Ractors run at the same time

        Examples:
          rb2c build main.rb -o shop --trim
          rb2c build -o dist/shop --platform all
      TEXT

      'run' => <<~TEXT,
        Build a script, run it, and leave nothing.

        Usage: rb2c run [options of build] [script] [arguments]

        What comes after the script is for the script.

        Example:
          rb2c run main.rb one two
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
        Find what should not go in the file: secrets, tests, a wrong command.

        Usage: rb2c audit [folder] [options]

        Options:
          --fix               Write what stays out in .rb2cignore
          --command TEXT      The command that `rb2c build` will get
          --keep FOLDER       The folder that `rb2c build` will get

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

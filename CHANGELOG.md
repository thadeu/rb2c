# Changelog

## Unreleased

- A pack made on Linux with a static Ruby built with `--enable-load-relative` (such as from `mise`) no longer loses
  its standard library from `$LOAD_PATH` at startup.

## 0.1.2 - 2027-01-01

- An image for a `Dockerfile`: `COPY --from=ghcr.io/thadeu/rb2c /rb2c /usr/local/bin/rb2c`.
- `install.sh` finds the latest version without the API of GitHub, which answers only 60 times an hour for each address. A `docker build` or a CI
  could stop there with a 403.

## 0.1.1 - 2027-01-01

- `rb2c version` says the commit that it was made from: `rb2c version 0.1.1 (1a2b3c4) darwin/arm64`.

## 0.1.0 - 2026-12-31

The first version.

- A recursion with no end in a Thread could stop the program with an error that no `rescue` got.
- YJIT is on in every file of rb2c, also with `--static`, and in `rb2c run`. `RUBY_YJIT_ENABLE=0` turns it off.
- Lists of lists can be C: `a[i][k]`, `a.map { |row| row.sum }`, and new ones as `Array.new(n) { Array.new(n, 0.0) }`. Two matrices of 120 x 120 take
  1.9 ms, and not 66 ms.
- The lists that a method makes are numbers in C until the `return`, and no more an object for each item. They can also have `true` and `false`.
- `make calc` compares with the numbers of Spinel, and keeps each run in `bench/calc`.
- `rb2c ext` compiles the methods that calculate, and makes an extension for the Ruby that runs.
- A method can have defaults and keywords. Ruby still reads the arguments, so its errors, `arity` and `parameters` are the same.
- `rb2c build main.rb` makes one file from a script, with the Ruby and the gems that are installed. It takes what the script requires, or all of
  its folder when the code uses it, and says why.
- It works with Ruby 4.0 and newer. `--static` always has Ruby 4.1 inside.
- `rb2c build` makes a file for the machine where it runs: Linux or a Mac, with no Docker. `RB2COS` and `RB2CARCH`, as `GOOS` and `GOARCH`, make
  one for another Linux, with Docker.
- The options and the variables of Go: `-o`, `-C`, `-v`, `-x`, `rb2c run`, `rb2c env`, `rb2c tool dist list`, `RB2CFLAGS` and `RB2CMAXPROCS`.
- `rb2c build` prints one line, and a ball turns while it works. `-v` prints each step.
- `RB2C_ENV=.env ./shop` and `rb2c run --env .env` take the variables of a file. Without a `main.rb`, `./shop --env .env COMMAND` does too.
- `rb2c build` is as `go build`: it gets the file that starts, from any folder, or takes the `main.rb` of a folder. The first `Gemfile` above it
  says where the app begins. There is no `.rb2c`, no `--command`, no `--volume` and no rule for a `config.ru`: rb2c knows nothing of a framework,
  or of the folders of the data.
- An app without a `main.rb` is built too, and then the first argument is what it runs: `./shop bin/rails server`. With no argument, it shows
  examples.
- `ruby`, `bundle` and the commands of the gems are in the `PATH` of a file, so `bundle exec`, and `exec` or `system` in the app, start the ones
  that are inside.
- Every file opens in `~/.cache/rb2c`, or in `RB2C_DATA`.
- [Ract](https://github.com/thadeu/ract) is in every file, for `require 'ract'`. The version of a `Gemfile` wins.
- rb2c needs Ract, so the gem needs Ruby 4.1. The apps can still have Ruby 4.0.
- The build copies Ruby, the gems and the app at the same time, each one in a `go`. For a Rails app on a Mac it takes 2.2 s, and not 2.8 s.
- A file that starts from a `bundle exec` does not load the Bundler of the machine.
- With a home that is a link, a gem of Ruby could take the place of the one of the app.
- `rb2c audit` finds a SQLite database that git leaves out, and `log` and `tmp`.
- A pack has no environment of its own: it does not set `RAILS_ENV` or `RACK_ENV`, and has the gems of all the groups. `BUNDLE_WITHOUT` leaves
  some out.
- While it works, a command shows for how long. The first start of a file does too, while it opens.
- `rb2c run` runs a script or an app with its methods in C, with the Ruby of the machine, and makes no file.
- An app with 51,000 files in its gems: the build takes 5 s, and not 21 s, because rb2c reads the Ruby of the gems where it is. The first start
  of the file takes 3 to 4 s, and not 5 s, because 4 threads write its files.
- `rb2c build --trim` makes a smaller file, with xz. `--docker` needs no Ruby on the machine, and makes a file for Linux.
- `rb2c build --platform all`, or a list as `linux/amd64,linux/arm64`, makes a file for each system at the same time, with the system in its
  name.
- `rb2c test` runs the tests of an app with its methods in C.
- The first `build`, `check` or `audit` of an app writes `.rb2cignore`.
- `rb2c help build`, and a shorter `rb2c help`.
- A file that rb2c made before, and the folder where it opened, never go into a new one.
- `install.sh`, for Linux and for a Mac, and a formula of Homebrew.
- `rb2c build --static` makes a smaller binary, with a static CRuby inside.
- `rb2c build folder` makes one file from an app with a Gemfile, such as a Rails app: Ruby, the gems, the libraries of the system and the app.
  `--lib` adds a library that a gem opens by itself.
- **All the folder goes into the pack, and `.rb2cignore` says what stays out**, with the rules of a `.gitignore`. rb2c leaves nothing out by
  itself any more, also no secret: it only prints the ones that are inside.
- `rb2c build -o out/shop` makes the folder `out` when it is not there.
- `docs/use-with-rails.md`: a Rails app in production, with Docker.
- `rb2c build` and `rb2c audit`, with nothing after them, take the folder where they run. The file gets the name of the folder.
- `rb2c audit` finds secrets, and folders that are only for a developer. `--fix` writes `.rb2cignore`.
- `--env KEY=value` for a variable that the machine may not have.
- The methods in any `.rb` file of the app can be C, and not only those of `app`, `lib`, `bin` and `exe`. A template that is not Ruby does
  not stop the build.
- A pack does not take the last pack and its data with it, which made each build larger.
- `# rb2c: ruby` over a method keeps it in Ruby.
- `make fuzz` writes random methods, calls them with good and bad arguments, and compares the answers of Ruby and of C.
- A minus before a negative float, `-(-1.5)`, gave C that gcc did not accept, and the build stopped.
- A call from a class with a parent or a module no longer goes to a method outside of every class, which gave a wrong answer when the parent
  had one of that name.
- `make bin` makes one file of rb2c itself.
- The C reads `@variables`, and knows `map`, `each_slice`, `max`, `min`, `first`, `last`, `sum` without a block, `round(digits)` and `Array.new`.
- Strings as bytes: `getbyte`, `setbyte`, `each_byte`, `bytes`, `unpack` and others. When the C gives up, a string that it changed goes back
  to how it was before Ruby starts again.
- New strings and lists: `''.b`, `<<`, `reverse`, `pack('C*')`, `[]`, `list[i] = x`.
- Tables in constants, such as `ALPHABET = '...'` and `TABLE = [...].freeze`. A constant is found from the place that reads it, and no
  longer only by its name, which could take one of another class.
- `case`, `for`, `raise`, `tap`, `nil` in an argument, arguments that are not used, and functions of a module.
- `rb2c build folder --gem NAME` also compiles a gem.
- A packed app does not load the gems of the machine any more when `BUNDLE_PATH` or `BUNDLE_GEMFILE` is set there.
- Methods with `secure`, `constant_time` or `fixed_length` in the name stay in Ruby: their time must not depend on the value.
- `rb2c check` shows a table of the methods: which go to C, and why the others stay in Ruby. With no file, it takes all of the folder.
- `rb2c c` prints the C.

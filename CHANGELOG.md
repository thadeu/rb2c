# Changelog

## Unreleased

The first version, an experiment.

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
- `./shop --env .env` and `rb2c run --env .env` take the variables of a file. `RB2C_ENV=.env` does it for every pack.
- An app with a `config.ru` says what it runs, and the folders that it writes, in a file `.rb2c`. rb2c knows nothing of Rails any more, so Sinatra
  and Hanami work in the same way. `--command` and `--volume` do it without the file.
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
- A file that rb2c made before, and its `.data` folder, never go into a new one.
- `install.sh`, for Linux and for a Mac, and a formula of Homebrew.
- `rb2c build --static` makes a smaller binary, with a static CRuby inside.
- `rb2c build folder` makes one file from an app with a Gemfile, such as a Rails app: Ruby, the gems, the libraries of the system and the app.
  `--command` picks what it runs, and `--lib` adds a library that a gem opens by itself.
- **All the folder goes into the pack, and `.rb2cignore` says what stays out**, with the rules of a `.gitignore`. rb2c leaves nothing out by
  itself any more, also no secret: it only prints the ones that are inside.
- `rb2c build -o out/shop` makes the folder `out` when it is not there.
- `docs/use-with-rails.md`: a Rails app in production, with Docker.
- `rb2c build` and `rb2c audit`, with nothing after them, take the folder where they run. The file gets the name of the folder.
  Without a `config.ru`, it runs `main.rb`, `app.rb`, or the only script.
- `rb2c audit` finds secrets, folders that are only for a developer, old packs and a wrong command. `--fix` writes `.rb2cignore`.
- `--volume public/uploads` for more folders that the app writes, and `--env KEY=value`.
- The methods in any `.rb` file of the app can be C, and not only those of `app`, `lib`, `bin` and `exe`. A template that is not Ruby does
  not stop the build.
- A pack does not take the last pack and its data with it, which made each build larger.
- The build says when the command is not there. Before, only the pack said it.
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

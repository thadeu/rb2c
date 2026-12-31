# One file from a script or an app

## A script

```bash
rb2c build main.rb
./main                 # on a machine without Ruby
```

The file that starts can have any name, and be in any folder, as with `go build`:

| | Starts with | Makes |
|---|---|---|
| `rb2c build tools/import.rb` | `tools/import.rb` | `import` |
| `rb2c build -o api apps/api/cmd/main.rb` | that file | `api` |
| `rb2c build -o api apps/api/cmd` | the `main.rb` of that folder | `api` |
| `rb2c build` | the `main.rb` of this folder | a file with the name of the folder |

All the arguments go to it, and it runs in the folder where you are: `./api one two` is `ruby main.rb one two`.

The file is for the machine where you build it, and [for another one](targets.md) with `RB2COS` and `RB2CARCH`. rb2c reads `main.rb` and follows
what it requires:

| | |
|---|---|
| The code only requires files | `main.rb` and those files go in, and nothing else of the folder |
| The code uses its folder: `__dir__`, `__FILE__`, `load`, or a `require` with an expression | **all of the folder** goes in, with the assets |
| There is a `Gemfile`, in its folder or above it | all of the folder of that `Gemfile`, and its gems |
| There is no `Gemfile` | the gems that the code requires by name, and the gems that those need |

It prints one line. With `-v`, it says what it did:

```text
  inside: all of /home/me/blog, because main.rb:3 uses __dir__
```

`File.read('data.txt')`, without `__dir__`, reads from the folder where you **run** the program, as in Ruby. So that file does not go in.
To have it inside, read it with `"#{__dir__}/data.txt"`. When all of the folder goes in, `.rb2cignore` says what stays out.

A gem that is only required with an expression, such as `names.each { require it }`, is not found. Put it in a `Gemfile`.

### Smaller, with --static

`rb2c build main.rb --static` puts everything in the binary itself, and opens no files on the machine. It is only for Linux:

| | Normal | `--static` |
|---|---|---|
| Size of `puts 1` | 13.9 MB | 11.7 MB |
| Start and end | 10.3 ms | 2.2 ms |
| The first run | 92 ms, to open its files | 2.2 ms |
| Gems, OpenSSL, YAML, `DATA`, assets | yes | no |
| YJIT | yes | yes |
| Runs on Alpine | yes | no |
| Needs | Ruby 4.0 or newer | the static Ruby 4.1 of `make runtime` |

### A smaller file, with --trim

`rb2c build --trim` uses xz in the place of gzip, and leaves out what a gem needs only to be installed: the source of its C, its tests and its
types. The build takes longer, so use it for the last one:

| On a Mac | Normal | `--trim` |
|---|---|---|
| A script | 9.6 MB, in 1.2 s | 6.8 MB, in 2.2 s |
| A new Rails 8.1 app | 35.7 MB, in 3.5 s | 21.2 MB, in 6.9 s |

On Linux, the same script goes from 13.9 MB to 9.7 MB. A gem that reads its own `ext/` while it runs does not work with `--trim`. We know of none.

### Run, with the methods in C

`rb2c run` is for the time when you write the code. It uses your Ruby and your gems, and makes no file, so it starts at once:

```bash
rb2c run main.rb one two          # what comes after the script is for the script
rb2c run one two                  # the main.rb of this folder
rb2c run . bin/rails console      # an app without a main.rb: a command of it
```

It runs in your folder, with the database that you use there.

### Test, with the methods in C

`rb2c test` runs your own tests, with the methods that calculate in C, before you make the file:

```bash
rb2c test                        # RSpec when there is `spec/`, and if not the tests of `test/`
rb2c test spec/price_spec.rb     # the arguments are for them
```

```text
2 methods in C
....
4 examples, 0 failures
```

When no test loads a file with a method in C, it says which one. Your files do not change: Ruby gets the other text of a file when it loads it. SimpleCov does not count those files.

## An app with a Gemfile

`rb2c build` also makes one file from a whole app, such as a Rails app. The machine that runs it needs no Ruby, no Bundler and no gems.

```bash
# where the app already runs: Ruby 4.0 or newer, `bundle install` done, assets built
cd shop
rb2c build                  # makes the file `shop`

# on a machine without Ruby
export RAILS_ENV=production SECRET_KEY_BASE=...
./shop bin/rails db:prepare
./shop bin/rails server
```

It is not a new way to run Ruby. It is **your CRuby** with your gems, so what works in the app works here too: C extensions, OpenSSL,
YAML, Zeitwerk, views, credentials and YJIT.

For production with Docker, see [Use with Rails](use-with-rails.md).

### Without a main.rb

The file is ready, but it starts nothing by itself. The first argument is a command of the app, or of a gem, and it runs in the folder of the
app:

```bash
./shop bin/rails console
./shop rake -T
./shop puma -p 3000
./shop bundle exec sidekiq -C config/sidekiq.yml
./shop                      # says which commands there are in bin/
```

### With a main.rb

Write one to start the app with only `./shop`:

```ruby
# main.rb
Dir.chdir(__dir__)
ARGV.replace(['bin/rails', 'server']) if ARGV.empty?

exec(*ARGV)
```

It gets all the arguments, so this one also does `./shop bin/rails db:migrate`. It does the same with `ruby main.rb`. For Sinatra, Hanami or a
job, write the command of it: `['bundle', 'exec', 'puma']`.

`__dir__` is the folder of the app. Without the `chdir`, the program runs in the folder of the person, as a command line tool needs.

In a file of rb2c, `ruby`, `bundle` and the commands of the gems are first in the `PATH`. So `exec`, `system` and `spawn` start the ones that are
inside, and never the ones of the machine.

### The data is not of the file

As a program of Go, the file does not know which folders your app writes. **Each version opens in its own folder, so what the app writes inside
of its own folder is not there in the next version.** In production, say where the data is with a variable, and Docker keeps that folder:

```yaml
# config/database.yml
database: <%= ENV.fetch("STORAGE", "storage") %>/production.sqlite3
```

PostgreSQL, MySQL and S3 need nothing. The uploads of the users need the same as SQLite.

## Ract is inside

[Ract](https://github.com/thadeu/ract) is in every file of rb2c, with no `Gemfile` and nothing to install: Go in Ruby, with `go`, chans and wait
groups. Nothing loads it before you ask:

```ruby
# main.rb
require 'ract'

def prime?(number) = number > 1 && (2..Integer.sqrt(number)).none? { |divisor| (number % divisor).zero? }

tasks = (0..3).map { |part| Ract.go { (1..50_000).count { |n| prime?(part * 50_000 + n) } } }

puts Ract.all(tasks).sum    # 17984
```

The methods in C work inside of a `go` too. When your `Gemfile` has Ract, the file has that version, and not the one of rb2c. It needs an app with
Ruby 4.1 or newer. With Ruby 4.0, everything else works, and `require 'ract'` does not find it.

## What is inside

| | |
|---|---|
| Ruby | the `ruby` that is in the `PATH`, with its library |
| Gems | those of the Gemfile, as they are installed. `BUNDLE_WITHOUT` leaves out groups, see below |
| Libraries | each `.so` that Ruby and the gems need, with the libc. So it also runs on Alpine, and on an older Linux. On a Mac, the libraries of Homebrew, and not the ones of macOS |
| Ract | the one of rb2c, or the one of your `Gemfile`. It is about 40 KB |
| System | the certificates for HTTPS, and the time zones when the app has the gem `tzinfo`, as Rails does |
| App | the folder, without what `.rb2cignore` says |
| C | the methods of the app that calculate, in any `.rb` file, and of the gems of `--gem`. It needs gcc only when there are some |

**All the groups of the `Gemfile` go in**, so the file runs in any environment. For a server, leave out what it does not need, as with
`bundle install`:

```bash
BUNDLE_WITHOUT=development:test rb2c build
```

Name all the groups of a gem: one in `group :development, :test` stays when you leave out only `development`.

The file is smaller, and then it does not run in `development`. The setting of `bundle config` does the same.

## What goes in

**The first `build`, `check` or `audit` of an app writes `.rb2cignore`**, with the secrets, the tests and the other things that `rb2c audit` finds,
and says it. An app is a folder with a `Gemfile`. After that, the file is yours, and only `audit --fix` changes it.

**All the folder, and you decide what stays out**, with a `.rb2cignore`. Its rules are those of a `.gitignore`:

```text
/.env
/spec/
*.psd
!logo.psd
```

After the first time, rb2c does not leave out a new secret for you. It prints `secrets inside: .env`, and goes on. It says the same of a folder that only a developer needs, such as `log`. The file is not encrypted: who has it can read all
that is inside. Give a secret to the app as an environment variable, such as `RAILS_MASTER_KEY`.

These never go in: the files that rb2c made before, with any name, the folders where they opened, and a second copy of the gems, when they are
installed inside the app.

## Audit

```bash
rb2c audit          # what is wrong. It only reads
rb2c audit --fix    # adds the lines to .rb2cignore, and changes nothing else
```

```text
  fix  .env: a secret, and who has the pack can read it
  fix  spec: the app does not need it to run (1.1 MB)
  you  Gemfile: the gems are not ready: puma-8.2.1 not found. Run `bundle install`
  tip  .rb2cignore: nothing is like `dcos`
```

| | |
|---|---|
| `fix` | `--fix` can do it: a secret, a SQLite database that git leaves out, a folder that is only for a developer, an old pack |
| `you` | only you can do it: gems that are not installed |
| `tip` | not an error: a line that does nothing, a file of more than 10 MB |

It ends with 1 when there is a `fix` or a `you`, so a CI can use it. It knows a secret by its name, or by the text of a `.pem`. It cannot
find one inside of your code.

## The first run

The first run opens the files. It takes about half a second for a new Rails app, a second for a large one, and 92 ms for a small script. The
next ones start as fast as the app does without rb2c.

| | |
|---|---|
| Usually | `~/.cache/rb2c/NAME` |
| `RB2C_DATA=/data` | there |
| There is no home where it can write | `/tmp/rb2c-USER/NAME` |

Each version has its own folder in `versions/`, and rb2c does not delete the old ones, because one can still be running. You can delete them
when nothing runs: the next start opens the files again.

The folder cannot be on a disk that is mounted with `noexec`.

## Variables

**A file with variables**, such as `.env`, is for when you try the file on your own machine:

```bash
RB2C_ENV=.env ./shop                  # any file of rb2c
./shop --env .env bin/rails server    # one without a main.rb. With it, all the arguments are for the main.rb
rb2c run --env .env                   # with no file
```

What the machine already has comes first, so in Kubernetes or in Docker nothing changes. The values are never inside the pack. It reads
`KEY=value`, `export KEY=value`, `'as it is'`, `"with \n and ${NAME}"` and comments.

`rb2c build --env KEY=value` gives a variable for when the machine has none, and **it is inside the pack**, so it is not for a secret.

**A pack has no environment of its own**, as a program of Go. It does not set `RAILS_ENV` or `RACK_ENV`, so without them Rails and Rack run in
`development`. The machine says it, or your `.env`: `RAILS_ENV=production ./shop bin/rails server`.

## Gems in C

A gem stays as it is, except the ones that you name:

```bash
rb2c build --gem chunky_png --gem rqrcode_core
```

`rb2c check` on the folder of a gem says if it is worth it. With `chunky_png` 1.4, 22 methods go to C. An image of 600 x 400:

| | Ruby | YJIT | rb2c |
|---|---|---|---|
| read, with the paeth filter | 144 ms | 41 ms | **8.8 ms** |
| write, with the paeth filter | 155 ms | 34 ms | **22 ms** |
| read, with a colour table | 20 ms | 6.9 ms | 20 ms |
| write, without a filter | 23 ms | 22 ms | 23 ms |

This table is with YJIT off in rb2c. The colours of the last two come from an object, which the C cannot read, so Ruby does the work. There a
file of rb2c has the speed of the YJIT column, because YJIT is on in it.

## What it does not bring

- **Programs** that the app runs, such as `ffmpeg` or `psql`.
- **A library that a gem opens by itself.** `ldd` does not see it. Add it by name: `--lib libvips.so.42`.
- Another architecture. Build on arm64 for arm64, and on x86-64 for x86-64.

## Real apps

On 2026-12-30, two Rails 8.1 apps ran like this in Debian without Ruby, and their code did not change:

| | One with SQLite and Solid Queue | One with PostgreSQL and libvips |
|---|---|---|
| Build | 5.2 s | 2.7 s |
| File | 59 MB | 74 MB |
| Methods in C | none | 1 |

The method in C makes the waveform of a song, from a million samples: 19 to 24 ms in Ruby and 600 µs in C, with the same answer. The whole job
went from 145 to 122 ms, because most of its time is in `ffmpeg`. Starting Rails takes the same time as before.

**A normal web app does not get faster.** What it gets is one file.

Some versions of gems have no build for Ruby 4.1. In both apps, `nokogiri`, `sqlite3`, `ffi` or `pg` needed a newer version in the
`Gemfile.lock`. That is part of moving to Ruby 4.1, with rb2c or without it.

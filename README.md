<p align="center">
  <img src="./docs/assets/icon.png" alt="rb2c" width="280">
</p>

<p align="center">
  <b>Your Ruby, with the speed of C. And your app in one file.</b>
</p>

# rb2c

rb2c finds the methods of your Ruby code that calculate, and compiles them to C. You write no types, and you change no code. The rest stays in
Ruby. Then it puts all of it in **one file**, for Linux or for a Mac, that runs on a machine without Ruby.

```bash
rb2c build && ./shop         # in the folder `shop`
```

[![A request with 1.3 million calculations. On Puma, 1,091 requests per second with YJIT and 4,191 with rb2c](docs/assets/rb2c.gif)](docs/assets/rb2c.mp4)

## Table of Contents

- [Why](#why)
- [Install](#install)
- [Quick start](#quick-start)
  - [A script](#a-script)
  - [A program in any folder](#a-program-in-any-folder)
  - [A Rails app](#a-rails-app)
  - [Which gems go in](#which-gems-go-in)
  - [For another machine](#for-another-machine)
  - [Production, with Docker](#production-with-docker)
  - [In parallel](#in-parallel)
- [Is it for you?](#is-it-for-you)
- [How fast?](#how-fast)
  - [A calculation](#a-calculation)
  - [In a web server](#in-a-web-server)
  - [Size and start](#size-and-start)
- [Commands](#commands)
- [How it works](#how-it-works)
- [What it does not do](#what-it-does-not-do)
- [Documentation](#documentation)
- [Work on it](#work-on-it)
- [Contributing](#contributing)
- [License](#license)

## Why

Ruby is good for almost all of an app. Two things are hard:

| The problem | The usual answer | With rb2c |
|---|---|---|
| One method calculates, and it is slow | Write it again in C, Rust or Go, and take care of two languages | The same method, in C, made from your Ruby |
| A deploy needs Ruby, Bundler, the gems and their libraries | A large image, or a server that somebody prepares | One file |

You can use only the second one. An app that calculates nothing still becomes one file.

## Install

```bash
curl -fsSL https://raw.githubusercontent.com/thadeu/rb2c/main/install.sh | sh
```

Or with Homebrew:

```bash
brew install thadeu/tap/rb2c
```

In a `Dockerfile`, one line, and it needs no `curl` and no `apt`:

```dockerfile
COPY --from=ghcr.io/thadeu/rb2c /rb2c /usr/local/bin/rb2c
```

| You have | You need |
|---|---|
| Linux | Ruby 4.0 or newer, and gcc when some methods go to C |
| A Mac, with Apple Silicon or Intel | Ruby 4.0 or newer, and `xcode-select --install`. Docker only to build for Linux |

More in [Install](docs/install.md).

## Quick start

### A script

```ruby
# app.rb
def prime?(number) = number > 1 && (2..Integer.sqrt(number)).none? { |divisor| (number % divisor).zero? }

puts (1..200_000).count { |number| prime?(number) }
```

```bash
rb2c check app.rb         # which methods go to C. It only reads
rb2c build app.rb         # makes the file `app`
./app
```

The methods that calculate are in C, and what the script requires is inside: other files, gems and Ruby. More in
[A script](docs/apps.md#a-script).

### A program in any folder

As with Go, `build` gets the file that starts, and it can be in any folder:

```bash
rb2c build -o api apps/api/cmd/main.rb
./api
```

With no name, it takes the `main.rb` of this folder. The first `Gemfile` above the file says where the app begins, as a `go.mod`, and all of the
app goes in.

### A Rails app

```bash
cd shop

rb2c test                 # your tests, with the methods in C
rb2c build                # makes the file `shop`: Ruby, the gems, the libraries and the app

export RAILS_ENV=production
./shop bin/rails db:prepare
./shop bin/rails server
./shop bundle exec sidekiq
```

To start it with only `./shop`, write a `main.rb`. It is normal Ruby, and rb2c does not need to know your framework:

```ruby
# main.rb
Dir.chdir(__dir__)
ARGV.replace(['bin/rails', 'server']) if ARGV.empty?

exec(*ARGV)
```

The file is only a program: it has no environment of its own, and it does not know where your data is. The variables come from the machine, and the
place of the data too, as in any app of production.

It is your CRuby with your gems, so views, credentials, jobs, C extensions and YJIT work as before. More in
[An app with a Gemfile](docs/apps.md#an-app-with-a-gemfile).

### Which gems go in

**All the gems of the `Gemfile` go in, also those of `development` and `test`.** For production, leave them out, with the variable of Bundler:

```bash
BUNDLE_WITHOUT=development:test rb2c build
```

- **Name all the groups of a gem.** With `group :development, :test`, `BUNDLE_WITHOUT=development` leaves out nothing: the gem is still in `test`.
- **Then the file does not run in `development`.** When the app asks for a gem that is not there, the error says its group.
- **In one Rails app,** all the groups are 125 gems and 328 MB on the disk, and without these two they are 97 gems and 293 MB.

Go and Rust leave out the libraries of the tests by themselves, because the compiler sees each import. Ruby finds a `require` only when it runs, and
the name of a group can be any word. So rb2c does not guess: a gem that is missing would stop your app in production.

### For another machine

The file is for the machine where you build it. For another one, the variables are those of Go, with `RB2C` in the place of `GO`:

```bash
RB2COS=linux RB2CARCH=amd64 rb2c build -o bin/shop
```

What there is of Go, and what there is not: [Other machines, and the words of Go](docs/targets.md).

### Production, with Docker

The first part has Ruby, and builds the file. The last one is a small Debian and that file, with no Ruby and no gems. This is all of the
`Dockerfile` of a Rails app, and it takes the place of the one that Rails made:

```dockerfile
# Dockerfile
FROM ruby:4.1 AS build

COPY --from=ghcr.io/thadeu/rb2c /rb2c /usr/local/bin/rb2c
RUN apt-get update -qq && apt-get install --no-install-recommends -y libvips42

WORKDIR /shop
ENV RAILS_ENV=production BUNDLE_WITHOUT=development:test

COPY Gemfile Gemfile.lock ./
RUN bundle install

COPY . .
RUN SECRET_KEY_BASE_DUMMY=1 bin/rails assets:precompile
RUN rb2c build -o /out/shop --lib libvips.so.42

FROM debian:13-slim

RUN useradd --uid 1000 --create-home rails && install -d -o rails /data /storage
COPY --from=build /out/shop /usr/local/bin/shop

USER rails
ENV RAILS_ENV=production RB2C_DATA=/data STORAGE=/storage
EXPOSE 3000
CMD ["shop", "bin/rails", "server"]
```

```yaml
# compose.yml
services:
  web:
    build: .
    restart: unless-stopped
    environment:
      RAILS_MASTER_KEY: ${RAILS_MASTER_KEY:?}
      SOLID_QUEUE_IN_PUMA: 1
    ports:
      - "3000:3000"
    volumes:
      - storage:/storage

volumes:
  storage:
```

```bash
export RAILS_MASTER_KEY=$(cat config/master.key)

docker compose build
docker compose run --rm web shop bin/rails db:prepare
docker compose up -d
```

- **The data is in the volume**, and not in the file. With SQLite, [`config/database.yml` reads `STORAGE`](docs/use-with-rails.md#before-you-start).
- libvips is for the images of Active Storage. An app without `image_processing` does not need that line, and not `--lib`.
- For a version that does not change under you: `COPY --from=ghcr.io/thadeu/rb2c:0.1.2`.

A new Rails 8.1 app, with this:

| | `Dockerfile` of Rails | With rb2c |
|---|---|---|
| To download | 198 MB | **87 MB** |
| Image on the disk | 747 MB | **253 MB** |

The database, jobs in their own container, a new version and what can go wrong, step by step: **[Use with Rails](docs/use-with-rails.md)**.

### In parallel

[Ract](https://github.com/thadeu/ract) is inside of every file, so `go` is there with nothing to install:

```ruby
require 'ract'

tasks = 4.times.map { |part| Ract.go { heavy(part) } }
p Ract.all(tasks)
```

rb2c uses it too: it copies Ruby, the gems and the app in a `go` for each one. More in [Ract is inside](docs/apps.md#ract-is-inside).

## Is it for you?

**Yes, when your own code has loops over numbers or bytes.** This is normal Ruby, and nothing in it changed:

| Your app has | Ruby | YJIT | rb2c |
|---|---|---|---|
| 100 embeddings of 1536 numbers, cosine | 9.6 ms | 3.0 ms | **407 µs** |
| the nearest of 10,000 places | 1.0 ms | 417 µs | **47 µs** |
| the payment of a loan, 360 months | 1.1 ms | 397 µs | **42 µs** |
| moving average of 5000 prices, 30 days | 4.0 ms | 1.1 ms | **225 µs** |
| two texts of 220 letters, Levenshtein | 4.8 ms | 940 µs | **70 µs** |

Also risk, statistics, simulations, sound, images, checksums and encodings. [More numbers](docs/benchmarks.md#what-a-normal-app-calculates).

**Yes, for a few gems**, with `--gem`. With [`chunky_png`](docs/apps.md#gems-in-c), to read an image takes 8.8 ms. Ruby needs 144 ms, and 41 ms
with YJIT. Most gems have nothing for it.

**No, for what is in C already**: OpenSSL, bcrypt, Argon2, JSON, Nokogiri, and so the signature of a PDF. `BigDecimal` stays in Ruby too.

**No, to make normal pages faster.** They are hashes, strings, objects and a wait for the database. In the code of Rails 8.1, 909 of 13,920
methods can be C, and only **2** are worth it.

Do not guess. Ask it, and it changes nothing:

```bash
rb2c check                   # all of this folder, or: rb2c check lib/price.rb
```

```text
┌──────────────────┬─────────────────┬─────────┬──────────────────────────────────────────────────┐
│ Method           │ Where           │ Runs in │ Why                                              │
├──────────────────┼─────────────────┼─────────┼──────────────────────────────────────────────────┤
│ Price#payment    │ lib/price.rb:4  │ C       │                                                  │
│ Price#average    │ lib/price.rb:11 │ C       │                                                  │
│ Price#initialize │ lib/price.rb:2  │ Ruby    │ changes an @variable                             │
│ Price#double     │ lib/price.rb:15 │ Ruby    │ too small: it is in C only when other C calls it │
│ Price#label      │ lib/price.rb:17 │ Ruby    │ uses a text with a value inside                  │
└──────────────────┴─────────────────┴─────────┴──────────────────────────────────────────────────┘

2 of 5 methods go to C.
```

## How fast?

Ruby 4.1.0, Rust 1.92 and Go 1.27, in Docker on arm64 with 4 CPUs.

### A calculation

Less is better. Run them with `make bench`.

| | Ruby | YJIT | **rb2c** | Rust | Go |
|---|---|---|---|---|---|
| Primes, with `while` | 1107 ms | 117 ms | **40 ms** | 29 ms | 24 ms |
| Primes, with `(2..n).none? { }` | 1275 ms | 989 ms | **25 ms** | | |
| Mandelbrot | 495 ms | 207 ms | **15 ms** | 12 ms | 11 ms |
| Mask and CRC-32 of 1 MB | 87 ms | 33 ms | **3.0 ms** | 1.8 ms | 2.0 ms |
| Fibonacci, recursive | 41 ms | 5.5 ms | **4.9 ms** | 1.1 ms | 1.7 ms |
| Sum of a million floats | 18 ms | 14 ms | **1.9 ms** | 592 µs | 797 µs |
| JSON, hashes and strings | 4.8 ms | 4.1 ms | **4.5 ms** | | |

The last line is not faster: that code stays in Ruby.

### In a web server

A route that calculates the price of an option, with 1.3 million operations for each request. The three lines of Ruby run the same
calculation, from the same file. More requests and a smaller p99 are better:

| | Requests | p99 | Memory |
|---|---|---|---|
| Go, `net/http` | 4988 req/s | 24.0 ms | 8 MB |
| Rust, axum | 4620 req/s | 12.1 ms | 2 MB |
| **rb2c, [Kino](https://github.com/yaroslav/kino)** | **4560 req/s** | **8.0 ms** | 59 MB |
| **rb2c, Puma** | **4191 req/s** | **19.1 ms** | 123 MB |
| Ruby and YJIT, Puma | 1091 req/s | 57.8 ms | 125 MB |

p99 is the time in which 99% of the answers came. [All the numbers](docs/benchmarks.md#the-price-of-an-option).

### Size and start

The program of the primes and the others above, as one file:

| | Build | Size | Start and end |
|---|---|---|---|
| rb2c, `--static` | 0.4 s | 10.4 MB | 2.8 ms |
| rb2c, extension | 0.2 s | 68 KB | as Ruby |
| Rust | | 0.4 MB | 391 µs |
| Go | | 1.6 MB | 553 µs |

A `--static` binary has CRuby inside, and no gems. That part is built once, in about three minutes.

## Commands

| Command | What it does |
|---|---|
| `rb2c build cmd/main.rb` | One file from a Ruby file in any folder, and what it brings: its app, or the files that it requires |
| `rb2c build` | The same with the `main.rb` of this folder. An app without one says what to run later: `./shop bin/rails server`. It prints one line, and `-v` prints all |
| `rb2c test` | Runs your RSpec or Minitest with the methods in C, to see that nothing changes |
| `rb2c run main.rb` | Runs a script, or an app, with its methods in C and your Ruby. It makes no file, so it starts at once |
| `rb2c audit` | Says what is wrong before the build: secrets, a database, folders for developers. `--fix` writes `.rb2cignore`, and the first build of an app does it by itself |
| `rb2c check` | Shows which methods of this folder go to C, and why the others stay in Ruby. `rb2c check file.rb` looks at one file |
| `rb2c ext app.rb folder` | Only the C, as an extension for the Ruby that you have. Nothing is packed |
| `rb2c c file.rb` | Prints the C |

The most useful options of `build`:

| Option | |
|---|---|
| `-o bin/shop` | the name of the file |
| `--trim` | a smaller file: a new Rails app goes from 35.7 MB to 21.2 MB on a Mac |
| `--docker` | needs no Ruby on your machine, and makes a file for Linux |
| `--platform all` | a file for each system that this machine can make, at the same time. Or a list: `linux/amd64,linux/arm64` |
| `--gem chunky_png` | this gem also goes to C |
| `--lib libvips.so.42` | a library that a gem opens by itself |
| `--env KEY=value` | a variable for when the machine has none. A `.env` is for the file that you made: `RB2C_ENV=.env ./shop` |

## How it works

![rb2c build: the methods that calculate become C, the rest stays Ruby, and both go into one file with Ruby, the gems and the libraries. The file
opens itself the first time and starts its own Ruby. The C answers a call, or Ruby does when the C is not sure](docs/assets/flow.png)

1. **It reads** the code with Prism, and finds the methods that only work with numbers, bytes and lists of numbers.
2. **It finds the types.** Nobody writes them, so it compiles each method for Integer and for Float, and the rest comes from there.
3. **It checks each call.** When Ruby calls the method, the arguments pick the right C.
4. **It gives up when it is not sure.** An overflow, a division by zero or a `nil` stops the C, and **the Ruby method runs from the start**. So
   the answer, and the error, are those of Ruby.

The specs compare more than 119,000 answers of Ruby and of C, with bad arguments too, and `make fuzz` writes random programs to find a different
one. More in [How it works](docs/how-it-works.md).

## What it does not do

- It compiles only Integer, Float, `true`/`false`, lists of numbers, and strings as bytes. Text work such as `gsub`, and hashes, stay in Ruby.
- It reads an `@variable`, and does not change it. `*list`, `**options` and `&block` stay in Ruby.
- Methods that compare secrets stay in Ruby, [when their name says so](docs/limits.md#methods-that-compare-secrets).
- If someone changes `Integer#+`, the C does not see it.
- It does not hide your code. Who has the file can read it.
- Only Linux and macOS, on arm64 and x86-64, and only Ruby 4.0 or newer. For a Mac, you have to build on a Mac.

The complete list is in [Limits](docs/limits.md).

## Documentation

| Page | For |
|---|---|
| [Install](docs/install.md) | Linux, a Mac, another version, and how to remove it |
| [Other machines, and the words of Go](docs/targets.md) | `RB2COS`, `RB2CARCH`, and a table from Go to rb2c |
| [Use with Rails](docs/use-with-rails.md) | Rails in production, with Docker |
| [Move a Rails app that is in production](docs/move-a-rails-app.md) | The steps for an app that already runs, and what is easy to forget |
| [One file from a script or an app](docs/apps.md) | What goes in, `.rb2cignore`, `audit`, gems in C |
| [Limits](docs/limits.md) | What can be C, and what stays in Ruby |
| [Gaps](docs/gaps.md) | What is still hard, with numbers, for who wants to help |
| [How it works](docs/how-it-works.md) | The compiler and the file, from the inside |
| [Benchmarks](docs/benchmarks.md) | All the numbers, and how to measure them |

## Work on it

You need Docker. The repository has to be the current folder, and the app has to be inside it.

| Command | Does |
|---|---|
| `make test` | the specs, on Ruby 4.1. `make oldest` runs them on 4.0 |
| `make fuzz` | random programs for a minute, to find a wrong answer |
| `make bench` | the benchmarks |
| `make bin` | rb2c itself as one file, `tmp/bin/rb2c` |
| `make build APP=app.rb OUT=tmp/app` | one file from the script, with [what it needs](docs/apps.md#a-script) and Ruby |
| `make ext APP=app.rb OUT=tmp/app` | an extension: `ruby tmp/app/main.rb` |
| `make methods APP=app.rb` | which methods go to C, and why the others do not |
| `make c APP=app.rb` | prints the C |

With Ruby 4.1 or newer, and `bundle install`, `exe/rb2c` works without Docker, except `build --static`. On a Mac, `bundle exec rspec` runs the specs of the Mac.

The methods in C can run in many Ractors at the same time, so they also work inside the `go` of [Ract](https://github.com/thadeu/ract).

## Contributing

Read [CONTRIBUTING.md](CONTRIBUTING.md). A program that gives another answer in C is the most useful bug you can report.

## License

[MIT](LICENSE)

# One file from a script or an app

## A script

```bash
rb2c build main.rb
./main                 # on a machine without Ruby
```

`rb2c build` alone finds the script of the folder: `main.rb`, `app.rb`, or the only `.rb` that is there. The file gets the name of the folder.

The file is for the machine where you build it, and [for another one](targets.md) with `RB2COS` and `RB2CARCH`. rb2c reads `main.rb` and follows
what it requires:

| | |
|---|---|
| The code only requires files | `main.rb` and those files go in, and nothing else of the folder |
| The code uses its folder: `__dir__`, `__FILE__`, `load`, or a `require` with an expression | **all of the folder** goes in, with the assets |
| There is a `Gemfile` | all of the folder, and the gems of the `Gemfile` |
| There is no `Gemfile` | the gems that the code requires by name, and the gems that those need |

It prints one line. With `-v`, it says what it did:

```text
  inside: all of /home/me/blog, because main.rb:3 uses __dir__
```

`File.read('data.txt')`, without `__dir__`, reads from the folder where you **run** the program, as in Ruby. So that file does not go in.
To take all of a folder in any case, use `rb2c build -o blog --command main.rb`. When all of the folder goes in, `.rb2cignore` says what stays
out.

A gem that is only required with an expression, such as `names.each { require it }`, is not found. Put it in a `Gemfile`.

### Smaller, with --static

`rb2c build main.rb --static` puts everything in the binary itself, and opens no files on the machine. It is only for Linux:

| | Normal | `--static` |
|---|---|---|
| Size of `puts 1` | 13.9 MB | 10.4 MB |
| Start and end | 10.3 ms | 2.0 ms |
| The first run | 92 ms, to open its files | 2.0 ms |
| Gems, OpenSSL, YAML, `DATA`, assets | yes | no |
| YJIT | with `RUBY_YJIT_ENABLE=1` | no |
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
rb2c run                          # an app: the command of its .rb2c
rb2c run . rails console          # another command of the app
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

`rb2c build` of a **folder** makes one file from a whole app, such as a Rails app. The machine that runs it needs no Ruby, no Bundler and no
gems.

```bash
# where the app already runs: Ruby 4.0 or newer, `bundle install` done, assets built
cd shop
rb2c build                  # makes the file `shop`. It needs a file .rb2c, see below

# on a machine without Ruby
export RAILS_ENV=production SECRET_KEY_BASE=...
./shop rails db:prepare
./shop                      # the command of .rb2c
```

| | Reads | Makes |
|---|---|---|
| `rb2c build` | this folder | a file with the name of the folder |
| `rb2c build -o store` | this folder | `store` |
| `rb2c build ../blog` | `../blog` | `blog`, in this folder |

It is not a new way to run Ruby. It is **your CRuby** with your gems, so what works in the app works here too: C extensions, OpenSSL,
YAML, Zeitwerk, views, credentials and YJIT.

For production with Docker, see [Use with Rails](use-with-rails.md).

## The file `.rb2c`

A script needs no settings. An app with a `config.ru` does, because each framework starts in its own way, and rb2c does not guess:

```yaml
command: bin/rails server
volumes: [storage, log, tmp]
```

| | |
|---|---|
| `command` | what the file runs, in one line. It is a file of the app, or a command of a gem: `puma` for Sinatra, Roda or Hanami |
| `volumes` | the folders that the app writes, as the volumes of Docker. They are next to the file, in `shop.data`, and a new version finds them. What you have in them now does not go in |

**A folder that is not in `volumes` starts again with each version.** So say there the one of a SQLite database, and the one of the uploads.

**It goes to git**, as the `Gemfile` does. So the CI has it after `git clone`, and a `Dockerfile` after `COPY . .`. It has no secrets and no
variables: these come from the machine, or from [a file](#commands). `rb2c build`, `run`, `check` and `audit` read it. With no file, the options
say the same. They also win over it, and `--volume` adds to its folders:

```bash
rb2c build --command puma --volume storage
```

Without the two, the build stops and says what to write. A tool can have a `.rb2c` too, with `command: exe/tool`.

## What is inside

| | |
|---|---|
| Ruby | the `ruby` that is in the `PATH`, with its library |
| Gems | those of the Gemfile, as they are installed. `BUNDLE_WITHOUT` leaves out groups, see below |
| Libraries | each `.so` that Ruby and the gems need, with the libc. So it also runs on Alpine, and on an older Linux. On a Mac, the libraries of Homebrew, and not the ones of macOS |
| System | the certificates for HTTPS, and the time zones when the app has the gem `tzinfo`, as Rails does |
| App | the folder, without what `.rb2cignore` says |
| C | the methods of the app that calculate, in any `.rb` file, and of the gems of `--gem`. It needs gcc only when there are some |

**All the groups of the `Gemfile` go in**, so the file runs in any environment. For a server, leave out what it does not need, as with
`bundle install`:

```bash
BUNDLE_WITHOUT=development:test rb2c build
```

The file is smaller, and then it does not run in `development`. The setting of `bundle config` does the same.

## What goes in

**The first `build`, `check` or `audit` of an app writes `.rb2cignore`**, with the secrets, the tests and the other things that `rb2c audit` finds,
and says it. An app is a folder with a `Gemfile` or a `config.ru`. After that, the file is yours, and only `audit --fix` changes it.

**All the folder, and you decide what stays out**, with a `.rb2cignore`. Its rules are those of a `.gitignore`:

```text
/.env
/spec/
*.psd
!logo.psd
```

After the first time, rb2c does not leave out a new secret for you. It prints `secrets inside: .env`, and goes on. It says the same of a folder that only a developer needs, such as `log`. The file is not encrypted: who has it can read all
that is inside. Give a secret to the app as an environment variable, such as `RAILS_MASTER_KEY`.

These never go in: the files that rb2c made before, with any name, their `.data` folders, the folders that the app writes (see below), and a second copy of the
gems, when they are installed inside the app.

## Audit

```bash
rb2c audit          # what is wrong. It only reads
rb2c audit --fix    # adds the lines to .rb2cignore, and changes nothing else
```

```text
  fix  .env: a secret, and who has the pack can read it
  fix  spec: the app does not need it to run (1.1 MB)
  you  bin/shop: the command is not in this app
  tip  .rb2cignore: nothing is like `dcos`
```

| | |
|---|---|
| `fix` | `--fix` can do it: a secret, a SQLite database that git leaves out, a folder that is only for a developer, an old pack |
| `you` | only you can do it: a `.rb2c` that is not there, a wrong command, gems that are not installed |
| `tip` | not an error: a line that does nothing, a file of more than 10 MB |

It ends with 1 when there is a `fix` or a `you`, so a CI can use it. It knows a secret by its name, or by the text of a `.pem`. It cannot
find one inside of your code. It reads `.rb2c` too. When the build has `--command` or `--volume`, give it the same.

## The first run

The first run opens the files. It takes about half a second for a new Rails app, a second for a large one, and 92 ms for a small script. The
next ones start as fast as the app does without rb2c.

| | |
|---|---|
| A web app (it has a `config.ru`) | `./shop.data`, in the current folder |
| A tool | `~/.cache/rb2c/NAME` |
| `RB2C_DATA=/data` | there |

The `volumes` are there too, so **do not delete it between two versions**. In Docker, give each one a volume of Docker.

Each version of the app has its own folder in `versions/`, and rb2c does not delete the old ones, because one can still be running.

The folder cannot be on a disk that is mounted with `noexec`.

## Commands

```bash
./shop rails console        # a command of bin/
./shop rake -T              # or of a gem
```

**A file with variables**, such as `.env`, is for when you try the file on your own machine:

```bash
./shop --env .env                 # an app
./shop --env .env rails console   # an app, with one of its commands
RB2C_ENV=.env ./tool one two      # also for a tool, whose arguments are all its own
rb2c run --env .env               # with no file
```

What the machine already has comes first, so in Kubernetes or in Docker nothing changes. The values are never inside the pack. It reads
`KEY=value`, `export KEY=value`, `'as it is'`, `"with \n and ${NAME}"` and comments.

`rb2c build --env KEY=value` gives a variable for when the machine has none, and **it is inside the pack**, so it is not for a secret.

**A pack has no environment of its own**, as a program of Go. It does not set `RAILS_ENV` or `RACK_ENV`, so without them Rails and Rack run in
`development`. The machine says it, or your `.env`: `RAILS_ENV=production ./shop`.

A folder without `config.ru` is a tool. It has one command, and all the arguments go to it:

```bash
rb2c build -o mytool --command exe/mytool
```

`make bin` does this with rb2c itself, and gives `tmp/bin/rb2c`.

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

The last two are not faster. The colours come from an object, which the C cannot read, so Ruby does the work. Set
`RUBY_YJIT_ENABLE=1` to run it with YJIT. A Rails app does not need that: Rails turns YJIT on by itself, also in a pack.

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

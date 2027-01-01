# Other machines, and the words of Go

`rb2c build` makes a file for the machine where it runs: on a Mac for that Mac, on Linux for that Linux. The options and the variables have the
names of Go, with `RB2C` in the place of `GO`:

```bash
RB2COS=linux RB2CARCH=amd64 rb2c build -o bin/shop
```

## Targets

`rb2c tool dist list` prints them.

| Where you are | For | It uses |
|---|---|---|
| A Mac | that Mac | the Ruby and the gems of the Mac. No Docker |
| Linux | that Linux | the Ruby and the gems of the machine. No Docker |
| A Mac or Linux | `linux/arm64`, `linux/amd64` | Docker |
| Any of the two, with no Ruby | `linux/arm64`, `linux/amd64` | Docker, with `rb2c build --docker` |
| Linux | `darwin/arm64`, `darwin/amd64` | nothing can: make it on a Mac with that chip |

A Mac makes the file for its own chip only: `darwin/arm64` with Apple Silicon, `darwin/amd64` with Intel. The other one needs a Mac with that
chip.

**This is the difference with Go.** Go writes the code of every machine by itself. rb2c takes the Ruby and the gems in C that are installed, and
those are programs of one system. There is no target for Windows.

## Many at the same time

```bash
rb2c build -o dist/shop --platform all
rb2c build -o dist/shop --platform linux/amd64,linux/arm64
```

```
not made: darwin/amd64 needs a Mac with Intel
dist/shop-darwin-arm64: darwin/arm64, 9.9 MB, 0 methods in C, in 1.3 s
dist/shop-linux-amd64: linux/amd64, 14.2 MB, 0 methods in C, in 3.1 s
dist/shop-linux-arm64: linux/arm64, 14.0 MB, 0 methods in C, in 0.7 s
```

- **The system is always in the name**, also for a list with only one.
- **`all` is all that this machine can make**, and it says what is missing. A target that you name and it cannot make is an error, before the
  first build.
- When one fails, the others finish, and the command ends with an error.
- With `-v`, they run one after the other, so the text of two builds does not mix.
- `--platform` comes before `RB2COS` and `RB2CARCH`. `--lib` has the name of one system, so an app that needs it has to build each system by
  itself.

**In a CI**, Linux makes the two files for Linux, and only a machine with macOS makes the one for a Mac, one for each chip. For the Linux of the other chip, Docker
needs an emulator: in GitHub Actions that is `docker/setup-qemu-action`. We did not try it there.

## From Go to rb2c

| Go | rb2c | |
|---|---|---|
| `go build` | `rb2c build` | with no name, the program of this folder |
| `go build -o bin/shop` | `rb2c build -o bin/shop` | `-o bin/` also works, when the folder is there or the name ends in `/` |
| `go build -v` | `rb2c build -v` | each step, its time, and what is inside |
| `go build -x` | `rb2c build -x` | each command |
| `go build -C folder` | `rb2c build -C folder` | the first option, as in Go. It works in each command |
| `go build -ldflags="-s -w"` | the same line | it does nothing: rb2c always leaves out those symbols |
| `go run main.go a b` | `rb2c run main.rb a b` | with the exit code of the program. See [Run](apps.md#run-with-the-methods-in-c) |
| `go env GOOS` | `rb2c env RB2COS` | |
| `go version` | `rb2c version` | `rb2c version 0.1.0 darwin/arm64` |
| `go tool dist list` | `rb2c tool dist list` | |
| `GOOS`, `GOARCH` | `RB2COS`, `RB2CARCH` | |
| a loop with `GOOS` and `GOARCH` | `rb2c build --platform all` | See [Many at the same time](#many-at-the-same-time) |
| `GOFLAGS` | `RB2CFLAGS` | options for each `build` and `run` |
| `GOMAXPROCS=2 ./shop` | `RB2CMAXPROCS=2 ./shop` | how many **Ractors** run at the same time. See below |
| `CGO_ENABLED=0` | `rb2c build --static` | not the same, and only on Linux. See [--static](apps.md#smaller-with---static) |
| `go test ./...` | `rb2c test` | your RSpec or Minitest, with the methods in C. See [Test](apps.md#test-with-the-methods-in-c) |
| `go vet` | `rb2c audit`, `rb2c check` | not the same: what is wrong with the folder, and what goes to C |

`-race`, `-tags`, `-trimpath`, `-ldflags -X` and the others stop with an error, because rb2c has nothing like them. For a value of the build, use
`--env VERSION=1.2.3`, and read `ENV['VERSION']`.

`go mod` and `go fmt` have their own tools in Ruby, and rb2c does not take their place.

### RB2CMAXPROCS

In Ruby, threads of one process take turns, and only Ractors run at the same time. So `RB2CMAXPROCS` changes nothing in a program without
Ractors, and nothing in Puma: there, use `WEB_CONCURRENCY`. It gives the number to Ruby as `RUBY_MAX_CPU`.

4 Ractors with the same calculation, on an Apple M5 Pro:

| | Time |
|---|---|
| `RB2CMAXPROCS=1` | 3577 ms |
| `RB2CMAXPROCS=2` | 1828 ms |
| `RB2CMAXPROCS=4` | 927 ms |

## For a Mac

- It needs Ruby 4.0 or newer, and the tools of Apple: `xcode-select --install`.
- The libraries of Homebrew that Ruby and the gems use go in. For one that a gem opens by itself, use the name of the Mac: `--lib
  libvips.42.dylib`.
- **An older macOS may not run the file.** rbenv and Homebrew give you a Ruby for the macOS that you have, and `rb2c build -v` says which one that
  is. We did not try an older one. To support it, build there.
- The signature is only for your use, as with Go. A file that people download with a browser needs your certificate and the notarization of Apple:
  `codesign -f -s "Developer ID Application: ..." --options runtime shop`. We did not try the notarization.

## For another Linux

- **With no Ruby on your machine**, `rb2c build --docker` uses the Ruby of the image `ruby:4.1`. The file is for Linux, also when you are on a
  Mac.
- Go to the folder of the app first. Docker only gets the current folder, so a path outside of it is an error.
- The gems of the `Gemfile` are installed for Linux once, in a volume of Docker, also when they are already on your machine: a gem in C is for one
  system. The first time takes as long as `bundle install`.
- `Gemfile.lock` does not change. When it is only for a Mac, Bundler says so: `bundle lock --add-platform aarch64-linux x86_64-linux`.
- The Ruby is the one of `.ruby-version`, or the version that you have here. For another one: `RB2C_RUBY=4.0`.
- When a gem needs a library that the image `ruby:4.1` does not have, such as libvips, use the image of your app: `RB2C_IMAGE=my-app`. It needs
  Ruby, the gems and gcc.

# Install

## Linux

```bash
curl -fsSL https://raw.githubusercontent.com/thadeu/rb2c/main/install.sh | sh
```

It checks the sha256 of the file, and puts `rb2c` in `/usr/local/bin`, or in `~/.local/bin` when you cannot write there. To build, it needs
Ruby 4.0 or newer, and gcc when some methods go to C. `rb2c check` needs neither, and `rb2c audit` uses Ruby only
to look at the gems.

| Variable | |
|---|---|
| `RB2C_VERSION=0.1.0` | another version |
| `RB2C_INSTALL_DIR=~/bin` | another folder |

With a pipe, the variable goes to `sh`: `curl ... | RB2C_VERSION=0.1.0 sh`.

## Homebrew, on Linux and on a Mac

```bash
brew install thadeu/tap/rb2c
```

## On a Mac

The `curl` line works too. **rb2c makes files for Linux**, so on a Mac it runs in Docker, and what it makes does not run on the Mac itself:

```bash
cd blog
rb2c build main.rb
docker run --rm -v "$PWD":/app -w /tmp debian:13-slim /app/main
```

- Go to the folder of the app first. Docker only gets the current folder, so a path outside of it is an error.
- The file is for the same kind of machine as the Mac. For a server with x86-64: `RB2C_ARCH=amd64 rb2c build main.rb`.
- The gems of the `Gemfile` are installed for Linux, once, by `audit` or `build`, in a volume of Docker. The `Gemfile.lock` does
  not change. When it is only for a Mac, Bundler says so: `bundle lock --add-platform aarch64-linux x86_64-linux`.
- The Ruby is the one of `.ruby-version`, or 4.1 when there is no such file. For another one: `RB2C_RUBY=4.0 rb2c build`.
- When a gem needs a library that the image `ruby:4.1` does not have, such as libvips, use the image of your app: `RB2C_IMAGE=my-app rb2c
  build`. It needs Ruby and the gems.

## Remove

```bash
rm "$(command -v rb2c)"
rm -rf ~/.cache/rb2c ~/.local/share/rb2c
docker volume ls -q | grep ^rb2c- | xargs docker volume rm    # on a Mac
```

`~/.cache/rb2c` also has the files of the tools that you made with rb2c. They come back when a tool runs again.

## Make a release

1. Change `lib/rb2c/version.rb` and `CHANGELOG.md`.
2. Try it here: `make dist`, and then `RB2C_VERSION=X RB2C_URL=file://$PWD/tmp/dist sh install.sh`.
3. Push the tag `vX`. The workflow makes the GitHub release.
4. Copy `rb2c.rb` of the release to `Formula/` of the repository `homebrew-tap`.

# Install

```bash
curl -fsSL https://raw.githubusercontent.com/thadeu/rb2c/main/install.sh | sh
```

It checks the sha256 of the file, and puts `rb2c` in `/usr/local/bin`, or in `~/.local/bin` when you cannot write there. To build, it needs
Ruby 4.0 or newer, and:

| | |
|---|---|
| Linux | gcc, when some methods go to C |
| A Mac with Apple Silicon | the tools of Apple: `xcode-select --install` |
| Both | Docker, only to build [for another machine](targets.md) |

`rb2c check` needs none of these, and `rb2c audit` uses Ruby only to look at the gems.

| Variable | |
|---|---|
| `RB2C_VERSION=0.1.0` | another version |
| `RB2C_INSTALL_DIR=~/bin` | another folder |

With a pipe, the variable goes to `sh`: `curl ... | RB2C_VERSION=0.1.0 sh`.

## Homebrew, on Linux and on a Mac

```bash
brew install thadeu/tap/rb2c
```

## Remove

```bash
rm "$(command -v rb2c)"
rm -rf ~/.cache/rb2c
docker volume ls -q | grep ^rb2c- | xargs docker volume rm    # when you built for another machine
```

`~/.cache/rb2c` also has the files of the tools that you made with rb2c. They come back when a tool runs again.

## Make a release

1. Try it here: `make dist` on a Mac, and then `RB2C_VERSION=X RB2C_URL=file://$PWD/tmp/dist sh install.sh`.
2. Push a commit to `main` with the subject `tag(minor): what is new`. `patch`, `major` and `0.9.0` work too. When the CI is green, it writes the
   version and `CHANGELOG.md`, makes the tag, and then the release, with the files of Linux and of the Mac.
3. Copy `rb2c.rb` of the release to `Formula/` of the repository `homebrew-tap`. The commands are in [AGENTS.md](../AGENTS.md#after-each-release).

In place of the commit, `make tag minor` does the same from your machine, and asks before it pushes. `make tag minor DRY=1` only says the version.

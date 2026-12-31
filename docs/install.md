# Install

```bash
curl -fsSL https://raw.githubusercontent.com/thadeu/rb2c/main/install.sh | sh
```

It checks the sha256 of the file, and puts `rb2c` in `/usr/local/bin`, or in `~/.local/bin` when you cannot write there. To build, it needs
Ruby 4.0 or newer, and:

| | |
|---|---|
| Linux | gcc, when some methods go to C |
| A Mac | the tools of Apple: `xcode-select --install` |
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

1. Change `lib/rb2c/version.rb` and `CHANGELOG.md`.
2. Try it here: `make dist` on a Mac, and then `RB2C_VERSION=X RB2C_URL=file://$PWD/tmp/dist sh install.sh`.
3. `make release`, on a Mac. It makes the three files, and the GitHub release with the tag `vX`.
4. Copy `rb2c.rb` of the release to `Formula/` of the repository `homebrew-tap`.

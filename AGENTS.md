# rb2c

Compiles the Ruby methods that calculate to C, with no types written, and leaves the rest to CRuby. These rules are for everyone who changes
this repository, a person or an agent. Read [docs/how-it-works.md](docs/how-it-works.md) first.

## The rules of the project

- **The answer is the one of Ruby, always.** Same value, same class, same error, same message. Speed comes after.
- **When in doubt, give up.** In the C, `return false` sends the call back to Ruby. In the compiler, `skip 'why'` leaves the method in Ruby.
  Both are right answers. A wrong number is not.
- **The C can always stop.** It may run in part, and then Ruby runs the method from the start. So no effect can be in it: no output, no change
  of an object, no call to a Ruby method. A new list or string is fine: nobody sees it before the `return`. The only change is `setbyte`,
  because `rb2c_undo` puts each byte back.
- **Do not trust your memory of Ruby.** Look at the source of CRuby, or run it. In Ruby 4.1, `0.5 % 0.0` is a ZeroDivisionError and
  `0 ** Float::NAN` is 0.0.
- **The developer decides.** The packer does what `.rb2cignore` and the options say, and prints what can be a problem. An opinion goes to
  `audit.rb`, and only when it has no false alarms.
- **Random methods too.** What the compiler learns goes also to `fuzz/grammar.txt`. A seed that finds a wrong answer becomes a case in
  `spec/fixtures/cases/`, because the next change of the grammar makes another program of it.
- **A file is only a program,** as with `go build`. rb2c knows nothing of a framework, of a command, of an environment or of the folders of the
  data. A `main.rb`, the machine and Docker do.
- **No types to write.** rb2c has to work with the Ruby that people already have.
- **Honest numbers.** The README says where it does not help. Keep it so.

## Commands

```bash
make check                      # specs and RuboCop, both have to pass
make test
make c APP=file.rb              # the C of a file
make methods APP=file.rb        # which methods go to C, and why the others stay in Ruby
make oldest                     # the specs on Ruby 4.0. No `if` for a version, except in `tasks.rb`
make bench                      # against Ruby, YJIT, Rust and Go
make shell                      # inside, for one spec: bundle exec rspec spec/unit_spec.rb
```

`make` runs the specs on Linux, in Docker. On a Mac, `bundle exec rspec` runs them for the Mac, and the CI does
not: do it before a release. A change of `packer`, `linux`, `mac`, `launcher.c` or
of the C needs the two.

## Where things are

Each folder of `lib/rb2c/` is a namespace, and the file with its name is the class: `packer/archive.rb` is `RB2C::Packer::Archive`.

- `compiler`: reads the Ruby and writes the C. `program` (reads), `unit` (picks), `kinds` (types to try), `arguments` (defaults and keywords),
  `numbers` + `branches` + `loops` + `lists` + `strings` (the operations), `words` (why a method stays in Ruby), and `c/`, the C that is the
  same for every program.
- `builder`: gcc, the extension, and `--static`.
- `packer`: one file of a script or an app. `script` + `requires` (the file that starts, and what it needs), `contents` + `ignore` (what goes in),
  `ruby_files` + `gem_files` + `commands`, `archive` + `launcher.c`, and `linux`, `mac` + `mach_o` (the same methods for each system).
- `inside`: what runs in the Ruby of the app, and not in the one of rb2c. A `require` there can take the place of a gem of the app. It is not a
  namespace: each file is a program.
- `machine`: `target`, `docker` and `platforms` (other machines), and `outside` (the programs of this one).
- `audit`: what is wrong with an app, and its `secrets`.
- `cli`: a class for each command, and `swapped` (the methods in C for `run` and `test`, with no pack).
- `tui`: what a person sees. `screen`, `table` and `help`.
- `tasks`: work at the same time. `error`: what the user has to fix.

The rest:

- `runtime/Dockerfile`: the static CRuby (`runtime`), and the gems for the specs (`dev`).
- `spec/fixtures/cases/`: the app that Ruby and C both run. `spec/same_spec.rb` compares them.

## The C

- Every loop has the check for signals (`poll`), and every recursion the check of the stack (`GUARD`).
- Every operation goes into its own variable, in the order of Ruby. gcc removes them.
- Do not remove a flag of `Builder::FLAGS` or `Builder::GCC` without reading why it is there: without `-fno-thread-jumps`, gcc 14.2 gives wrong answers with NaN.
- Only `hook.c` and `main.c` call methods of Ruby.
- `launcher.c` uses only the libc and zlib. It is static on Linux.

## Style

- Follow `.rubocop.yml`. Fix the code, and do not turn a cop off to make it pass.
- One blank line between steps that do different things, and before `if`, `return` and loops, in Ruby and in C.
- A comment says why, not what. Use short and simple English.
- No dependencies, except Prism and Ract.
- A `go` sees a frozen copy of the object: a `step` gives back what it made, and `note` keeps it.

## Specs

- A new operation goes to `spec/fixtures/cases/`, with bad arguments: 0, negative, very large, `NaN`, infinity, `nil`, text, a mixed list, a frozen
  string, another encoding. For a string, print how it is after the call too.
- The same answer proves nothing if the C did not run. Check that too, as `pack_spec.rb` does with `source_location`.
- A bug fix starts with a spec that fails without the fix.
- Print floats by their bytes, as `main.rb` does. `0.1 + 0.2` and `0.3` have to be different.

## Docs

A change that people can see is not done without `docs/limits.md`, when it changes what can be C, and a line in `CHANGELOG.md`, under
`## Unreleased`. Document only what is in `main`, not what is planned.

## Commits

- Subjects as `feat:`, `fix:`, `docs:`, `refactor:`, `perf:`, `test:` or `ci:`. Add a `!` when it breaks what works today.
- One pull request for each idea.
- Only the maintainer releases. A commit of `main` with the subject `tag(minor): ...` makes a version, also when it comes from a merge. Do not use
  it, or change `lib/rb2c/version.rb`, in a pull request.

## After each release

**A release is not done before the formula of Homebrew has it.** No workflow does this, and until then `brew` installs the old version. When the
release is on GitHub, put its `rb2c.rb` in [homebrew-tap](https://github.com/thadeu/homebrew-tap):

```bash
tap=$(mktemp -d)
git clone --quiet git@github.com:thadeu/homebrew-tap.git "$tap"
gh release download vX.Y.Z -R thadeu/rb2c -p rb2c.rb -D "$tap/Formula" --clobber
git -C "$tap" commit -am "rb2c X.Y.Z"
git -C "$tap" push
```

Then look at it: `brew update && brew upgrade rb2c && rb2c version`. Never change the formula by hand: it comes from
`packaging/formula.rb.erb`.

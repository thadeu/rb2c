# How it works

```text
app.rb ── Program ── Unit ── Compiler ── app.c ── gcc ──┬── extension
          (Prism)   (which)  (the C)                    ├── one file with your Ruby and gems
                                                        └── one file with a static CRuby (--static)
```

| In `lib/rb2c/` | Does |
|---|---|
| `compiler/program.rb`, `constants.rb` | read the files: every method and every constant |
| `compiler/unit.rb` | picks what to compile, for which types, and writes the C file |
| `compiler/kinds.rb` | which types to try for each argument |
| `compiler/arguments.rb` | the arguments of a `def`, and what a call gives to each one |
| `compiler.rb` | the C of one method for one list of types |
| `compiler/numbers.rb`, `branches.rb`, `loops.rb`, `lists.rb`, `strings.rb` | the operations, `if` and `case`, the blocks that become loops, the lists and the strings |
| `compiler/words.rb` | why a method stays in Ruby |
| `compiler/c/head.c` | what C does in another way than Ruby: `/`, `%`, `**`, the sum of floats |
| `compiler/c/lists.c` | the lists that the C makes, and the lists of lists of the user |
| `compiler/c/values.c` | what comes from Ruby: `@variables`, constants and strings, and how to put a string back |
| `compiler/c/hook.c` | puts the C in the place of the Ruby method |
| `builder.rb`, `builder/` | the extension, and the binary of `--static` |
| `packer.rb`, `packer/contents.rb`, `ignore.rb`, `ruby_files.rb`, `gem_files.rb`, `commands.rb`, `archive.rb` | the file of a script or an app: what goes in |
| `packer/script.rb`, `requires.rb` | the file that starts, and what it needs: only the files that it requires, or all of its app |
| `packer/linux.rb`, `mac.rb`, `mach_o.rb` | the same for each system: its libraries, and how it becomes one file |
| `packer/launcher.c`, `inside/preload.rb`, `inside/start.rb` | the file of a script or an app: what runs first |
| `inside/survey.rb` | asks the Ruby of the app where its gems are |
| `inside/first.rb`, `inside/swap.rb` | the start of `rb2c run`, and the methods in C with no pack |
| `machine/target.rb`, `docker.rb`, `platforms.rb` | for which machine, how to build for a Linux that is not this one, and for many |
| `machine/outside.rb` | runs the programs of the machine |
| `audit.rb`, `audit/secrets.rb` | what is wrong with an app. The packer does not judge, it only obeys `.rb2cignore` |
| `cli.rb`, `cli/` | the commands |
| `tui/screen.rb`, `table.rb`, `help.rb` | what a person sees |
| `tasks.rb` | work at the same time, in the `go` of Ract |

`install.sh` and `packaging/` are how people get rb2c: the installer, and the formula of Homebrew.

## Types without types

A method with two arguments is compiled for `(Integer, Integer)`, `(Integer, Float)`, `(Float, Integer)` and `(Float, Float)`. When the code
calls `[]`, `each` or `sum` on an argument, it is a list of integers or of floats, and with `getbyte` or `bytesize` it is a string. An
argument that goes to another method gets the types that the other one needs.

From there, each value has one type: `a * 1.5` is a Float. A variable that is an Integer and then a Float stops the compilation, and the
method stays in Ruby. The same happens with a variable that can be `nil`. An argument that can be `nil` is one more type, and there `if x`
has only one side.

A list of types that does not compile is no problem: the others still work, and Ruby takes that one.

An `@variable` counts as an argument. The C reads it at the start, and again each time that other Ruby code could run, because another thread
can change it.

## Give up

This is the idea that keeps the answers right: the C can stop at any point, as if it never ran. It changes no object that Ruby knows, with one
exception, `setbyte`. It can make new lists and strings, and change those, because nobody sees them before the `return`.

```c
if (RB_UNLIKELY(__builtin_add_overflow(t7, t8, &t9))) return false;
```

On `false`, the entry calls the Ruby method with the same arguments. Ruby then gives a big integer, or raises the `ZeroDivisionError`, with
its own message and its own backtrace. The compiler never has to copy an error of Ruby.

So nothing that has an effect can be in the C: no `puts`, no `<<` on a list of the user, no `@total =`.

**`setbyte` on a string of the user** is an effect that the C can take back. Before each change it notes the place and the old byte, and when
it gives up it puts them back, from the last to the first. When the notes are larger than the string, a copy takes their place. Only then
the Ruby method runs, and it finds the string as it was.

## The hook

The source gets one call around each compiled `def`, on the same lines, so the lines of the errors do not move:

```ruby
RB2C.hook(self, 0, def total(n) = (1..n).sum { |i| i * i })
```

It keeps the Ruby method under another name, puts the C there, and gives back the visibility.

With a default or a keyword, the method stays the one of Ruby, and its first line asks the C:

```ruby
RB2C.keep(def total(n, by: 1); __rb2c = ::RB2C.try_0(self, n, by); return __rb2c unless ::RB2C::STAY.equal?(__rb2c);
  n.times.sum { |i| i * by }
end)
```

So Ruby makes the defaults and raises the errors of the arguments, and `arity` and `parameters` do not change. When the C gives up, it gives
`STAY`, and the method goes on. This line costs about 20 ns, and 2 ns with YJIT, so only a method that is worth it gets one.

## What is worth it

To go from Ruby into C has a cost. A small method, such as `a + b`, would be slower. So only a method with a loop, one that calls itself, or
one that calls those gets a hook. The small ones are still compiled, because C can call them.

## Lists

A list of the user is an Array of Ruby, and the C looks at the type of each item when it reads it. In a list of lists, it looks at each row too.

A list that the method makes is another thing. Nobody sees it before the `return`, so it is not an Array: it is a row of numbers of 8 bytes, one
after the other, as in C. The GC of Ruby takes care of its memory. At the `return` it becomes an Array. When two places have the same row, they
have the same Array too. A list of the user and a new one in the same variable do not fit together, and then the new one is an Array from the
start.

`[]` does not say what goes in. The compiler takes it as a list of integers. When it finds something else, it starts the method again, with the
right type for that `[]`.

## Loops and recursion

Every loop looks for signals from time to time. Without it, a `Timeout` would not work, and the GC of other Ractors would wait. To look is a call
to Ruby, and gcc cannot keep a value in a register around a call. So each loop is two: the one inside makes 1024 turns with no call, and the one
outside looks. A short loop inside of others adds its turns to the same number. A recursion
looks at the size of the stack, and gives up before the end of it: Ruby then raises its `SystemStackError`.

## The binary of --static

`runtime/Dockerfile` builds a static CRuby with YJIT. `rb2c build --static` then adds the C, and the bytecode of the app and of the files that it
requires. `boot.rb` changes `require` to look inside the binary first.

The libc is not inside. A binary made on Debian 13 needs a Linux with the same glibc, or newer.

## The file of a script or an app

An app looks for its files, so it needs real ones. `packer.rb` puts Ruby, the gems, the libraries and the app in a folder, and
`archive.rb` writes that folder after `c/launcher.c`, in gzip.

The launcher needs nothing: it is static. It opens the files once, with a lock, in a folder with the name of their SHA-256. Then it starts the
libc that is in there, and that one starts Ruby. This is why it runs on Alpine.

On a Mac it is another way to the same thing. No program there is without the libraries of macOS, and each file says where its libraries are. So
`mac.rb` copies the ones of Homebrew, writes the new place in each file, and signs it again. The gzip is a section of the program,
`__RB2C,__pack`, and not at its end, so one signature is good for all of it. The clang of Apple compiles the C, and the specs compare the same
119,000 answers there.

Ruby looks for its library where it was built, so `RUBYLIB` shows it the way. `RUBYLIB` comes before the gems, and then an old `json` of Ruby
would win over the one of the Gemfile. `preload.rb` puts the folders back in their normal order before anything else loads.

## How it is tested

- `spec/fixtures/cases` has methods written by hand, with good and bad arguments. Ruby and C have to print the same.
- `fuzz/` writes programs of 100 random methods with 100 calls for each one, from the lines of `fuzz/grammar.txt`. `make fuzz` runs new
  programs for a minute, and prints the method, the arguments and the two answers when they are not the same. `make fuzz SEED=123` runs
  one of them again. The specs run two that are always the same.

The random methods have numbers, lists, strings, blocks, loops and calls. They do not have classes with a parent, modules, threads or
Ractors: only the methods written by hand test these.

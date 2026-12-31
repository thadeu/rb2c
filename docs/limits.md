# Limits

rb2c needs **Ruby 4.0 or newer** to build, and the file has that same Ruby inside. It makes files for **Linux** and for
**macOS**, on arm64 or x86-64. For a Mac, you have to build on a Mac, and an older macOS may not run the file: see
[Other machines](targets.md).

`rb2c check file.rb` says which methods go to C, and gives the reason for each one that does not. A method that stays in Ruby still
works, with the speed of Ruby.

## What can be C

| | |
|---|---|
| Values | Integer (64 bits), Float, `true`, `false`, strings, lists of integers or of floats, lists of these lists, and an `@variable` with one of these. An argument can be `nil` when the method asks for it, as in `x ? 1 : 0` |
| Code | `if`, `unless`, `case` with numbers, ranges and strings, `for`, `raise`, `tap`, `while`, `until`, `loop`, `break`, `next`, `return`, `&&`, `\|\|`, `a, b = b, a + 1` |
| Arguments | required, with a default (`b = 2`), and keywords (`by:`, `by: 2`). The line `max \|\|= 10` can give a value to one that is `nil` |
| Blocks | `times`, `upto`, `downto`, `each`, `each_with_index`, `sum`, `count`, `any?`, `all?`, `none?`, `reduce(start)`, `inject(start)`, `map`, `each_slice`, `each_byte`, and two together, such as `list.each_slice(3).map` or `n.times.sum` |
| Lists | `[]`, `size`, `empty?`, `first`, `last`, `max`, `min`, `sum`, `dup`, `Array.new(size, number)`, `Array.new(size) { }` |
| Lists of lists | `a[i][k]`, `a.first.size`, `a.each { \|row\| }`, `a.map { \|row\| row.sum }`, one level deep. For an argument, the rows are all of integers or all of floats, and the first one is not empty |
| New lists | `[]`, `[a, b]`, `[[1, 2], [3]]`, `<<`, `push`, `list[i] = x`, `list[i] += 1`, `rows[i][k] = x`, only on a list that the method made. These can also have `true` and `false` |
| Strings | `getbyte`, `setbyte`, `bytesize`, `each_byte`, `bytes`, `size`, `empty?`, `byteslice(from, size)`, `text[i]`, `reverse`, `b`, `dup`, `+`, `*`, `==`, `unpack` |
| New strings | `''.b`, `+''`, `String.new`, `<<` of a byte or a string, `pack`. The formats are `C* c* n* N* v* V*` |
| Numbers | `+ - * / % **`, `& \| ^ ~ << >>`, comparisons, `div`, `modulo`, `fdiv`, `abs`, `succ`, `pred`, `floor`, `ceil`, `round`, `round(digits)`, `truncate`, `to_i`, `to_f`, `zero?`, `positive?`, `negative?`, `even?`, `odd?`, `nan?`, `finite?` |
| Math | `Integer.sqrt`, and of `Math`: `sqrt`, `cbrt`, `log` with one argument, `exp`, `sin`, `cos`, `tan`, `atan`, `sinh`, `cosh`, `tanh` |
| Calls | methods of the same program that can be C, functions of a module (`extend self`, `module_function`), and constants: numbers, strings and lists of numbers |

## What stays in Ruby

| | |
|---|---|
| Arguments | `*list`, `**options`, `&block`, `...` and `(a, b)`. Also `yield`, lambdas and `super`. A call to a block of Ruby would only save about 7 ns |
| Values | hashes, symbols, `BigDecimal`, dates and other objects, lists of other things, lists of lists of lists, and an integer in the code with more than 64 bits |
| Text | `"a#{b}"`, `to_s`, `split`, `gsub`, and a method that returns a text of the code, such as `'yes'` |
| Lists | to put a row of an argument into a new list, `transpose`, `flatten`, `select`, `sort`, `zip`, `each_with_object`, `step`, `reduce` without a start, `inject(:+)`, `list[0, 3]` |
| Numbers | `divmod`, `clamp`, `between?`, `gcd`, `digits`, `<=>`, `Math.log2` |
| Code | `rescue`, `ensure`, `@x \|\|= 1`, `a, b = list`, and a variable that is an Integer and then a Float |
| Changes | a method that writes an `@variable`, or that adds to a string or a list that it did not make |
| Types | a method that would need more than 64 lists of types, such as one with seven numbers, and one with more than 13 arguments |

This list is not complete: `rb2c check` is the one that knows.

A class with a parent or a module can have methods in C. What stays in Ruby is a **call** that can go to more than one place:

- to a method of the parent, or of a module that comes with `include`;
- to a method without a receiver, when another class of the program has one with the same name;
- to a method of another object, also an `attr_reader`. Write `@price`, and not `price`.

A constant has to be in the files, and visible from the place that reads it. One that comes from a superclass stays in Ruby.

### Small changes that help

- `(1..n).sum { it }` can be C, and `(1..n).sum` cannot. Ruby has a formula for that one, so it is fast already.
- rb2c knows that an argument is a string by what the method calls on it: `getbyte`, `setbyte`, `bytesize`, `each_byte`, `bytes`, `byteslice`,
  `b` or `unpack`. With only `text[i]` or `text.size`, it takes it for a list, and the method stays in Ruby. One `text.bytesize` is enough.
- Start with `total = 0.0`, and not with `0`, when the total is a Float.

### Methods that compare secrets

They stay in Ruby. Their time must not depend on the value, and rb2c cannot promise that. It knows them only by name, when it has `secure`,
`constant_time` or `fixed_length` in it. For another name, say it in the code. This mark keeps any method in Ruby, and the ones that call it:

```ruby
# rb2c: ruby
def same_token?(a, b)
```

## Where the answer can be different

rb2c looks at the program as it is written. These change it later, and the C does not see them:

- A new `Integer#+`, `Float#*` or any other method of a number, also with a refinement, and a new `sum` or `each` of a list.
- A method in C that is defined again while the program runs, when another method in C calls it.
- A constant that `const_set` or a `stub_const` changes, or that a file outside of the build defines again.

While a method changes a string of yours with `setbyte`, another thread can see it half done, as in Ruby. If the C then gives up, that
thread can also see it go back, before Ruby starts again.

An item of a list that another thread changes in the middle of a loop can be seen before or after the change, as in Ruby.

## Extension

- The files go to another folder, so `__dir__` and `__FILE__` are different.
- `require_relative` needs a text, not an expression, and only for files inside the folder of the app.

## One file of a script or an app

- Programs such as `ffmpeg` do not go in, and some libraries need `--lib`: see [what it does not bring](apps.md#what-it-does-not-bring).
- It has the time zones only when the app has the gem `tzinfo`, as Rails does. Without it, `ENV['TZ'] = 'America/Sao_Paulo'` gives **UTC**, and
  no error, on a machine without `/usr/share/zoneinfo`, such as Alpine.
- YJIT is on, for what stays in Ruby. `RUBY_YJIT_ENABLE=0` turns it off. For ZJIT, set `RUBY_ZJIT_ENABLE=1`, if the Ruby of the build has it.
- Nothing is encrypted: who has the file can read the code.
- It does not start from a folder with a space in its path, because Ruby cannot. `RB2C_DATA` gives another folder.

## With --static

- Only with Ruby 4.1, the one of `make runtime`.
- No gems, and no OpenSSL, YAML, Fiddle, PTY or Readline. The build stops when the script asks for one by name.
- `require` needs a text, not an expression: with one, the build goes on, and the program stops when it gets there.
- `DATA` and `__END__` do not work.
- The libc is not inside: it needs a Linux with the same glibc as the build, or newer. It does not run on Alpine.

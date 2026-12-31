# Contributing

Thank you for your help. You need Docker and make, and nothing else. On a Mac, run `bundle exec rspec` too.

```bash
make check                                # specs and RuboCop, as in the CI
make c APP=spec/fixtures/cases/cases.rb   # see the C
make fuzz                                 # random methods for a minute, to find a wrong answer
make help
```

## The most useful bug

A program that gives **another answer** with rb2c. Send the smallest method that shows it, the arguments, and the two answers. A method that
could be C and stays in Ruby is an idea, not a bug, and it is welcome too.

## Teach it a new method

For example, `Integer#digits_sum`:

1. Read what CRuby does, in its source. Look for the odd cases: negative numbers, `NaN`, 0, very large numbers.
2. Add it to `lib/rb2c/numbers.rb`, or to `loops.rb` when it has a block. When a case is difficult, give up: Ruby will do it.
3. Add a method that uses it to `spec/fixtures/cases/cases.rb`, and call it from `main.rb` with good and bad arguments.
4. Run `make check`. The answers of Ruby and of C have to be equal.
5. Add a line with it to `fuzz/grammar.txt`, and run `make fuzz`.
6. Add it to `docs/limits.md`, and a line to `CHANGELOG.md`, under `## Unreleased`.

## Pull requests

- One idea in each one. A large idea starts as an issue.
- A bug fix starts with a spec that fails without the fix.
- A change that should make something faster comes with numbers from `make bench`.
- Subjects as `feat:`, `fix:`, `docs:`, `refactor:`, `perf:`, `test:` or `ci:`.

[AGENTS.md](AGENTS.md) has the rules of the code, for people and for agents.

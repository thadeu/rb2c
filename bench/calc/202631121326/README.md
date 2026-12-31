# 202631121326

The first comparison with [Spinel](https://github.com/matz/spinel), at the commit `41d148d` of rb2c. The numbers of Spinel here are the reference
of the next runs. The same `calc.rb` runs in each column.

| | Ruby | Ruby, YJIT | rb2c | Spinel |
|---|---|---|---|---|
| Monte Carlo of an option | 276 ms | 68 ms | 16.0 ms | 15.9 ms |
| primes to 300,000 | 285 ms | 30 ms | 10.4 ms | 9.1 ms |
| Mandelbrot, 400 x 400 | 296 ms | 118 ms | 9.5 ms | 7.5 ms |
| `fib(30)` | 42 ms | 5.6 ms | 4.3 ms | 13 µs |
| loudness of 1,000,000 samples | 18 ms | 15 ms | 2.0 ms | 1.1 ms |
| CRC-32 of 1 MB | 39 ms | 14 ms | 1.9 ms | 1.9 ms |
| two matrices of 120 x 120 | 67 ms | 17 ms | 66 ms | 1.5 ms |
| text and a hash | 34 ms | 25 ms | 34 ms | 5.9 ms |

| | rb2c | Spinel |
|---|---|---|
| The file of `puts` | 14.1 MB, or 10.1 MB with `--trim` | 201 KB |
| The file of calc.rb | 14.1 MB | 661 KB |
| Build of calc.rb | 872 ms | 647 ms |
| First start | 104 ms | 300 µs |
| Next starts | 10.7 ms | 300 µs |

- **The matrices and the text stay in Ruby** in this version, so they have the speed of Ruby. YJIT is off in the file.
- gcc does most of the `fib(30)` of Spinel in the build, so its 13 µs are not the speed of a call.
- 12 programs of the `benchmark` folder of Spinel gave the same answers in both. Spinel was the faster one in all of them.
- Spinel does not compile an `eval`, stops at an integer with more than 64 bits if there is no `--int-overflow=promote`, and here did not run `ERB`
  or `encode` to ISO-8859-1. rb2c has all of Ruby inside.

Ruby 4.1.0, Spinel 2026.12.22.1, gcc 14.2, Docker on an Apple M5 Pro (arm64), 2 CPUs. The middle of the last 5 rounds of 8. For Spinel and rb2c, a
second run gave the same.

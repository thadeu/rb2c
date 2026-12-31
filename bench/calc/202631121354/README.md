# 202631121354

|  | Ruby | Ruby, YJIT | Ruby, ZJIT | rb2c | Spinel |
| --- | --- | --- | --- | --- | --- |
| Monte Carlo of an option | 288 ms | 69 ms | 149 ms | 17 ms | 16 ms |
| primes to 300,000 | 304 ms | 32 ms | 49 ms | 9.2 ms | 9.1 ms |
| Mandelbrot, 400 x 400 | 307 ms | 119 ms | 154 ms | 10 ms | 7.5 ms |
| `fib(30)` | 45 ms | 5.8 ms | 4.7 ms | 4.6 ms | 13 µs |
| loudness of 1,000,000 samples | 18 ms | 15 ms | 15 ms | 1.9 ms | 1.1 ms |
| CRC-32 of 1 MB | 40 ms | 14 ms | 14 ms | 2.0 ms | 1.9 ms |
| two matrices of 120 x 120 | 70 ms | 18 ms | 20 ms | 2.0 ms | 1.5 ms |
| text and a hash | 36 ms | 26 ms | 30 ms | 27 ms | 5.9 ms |

|  | rb2c |
| --- | --- |
| The file of `puts` | 14.1 MB |
| The file of calc.rb | 14.1 MB |
| Build of calc.rb | 953 ms |
| First start | 98 ms |
| Next starts | 11 ms |

ruby 4.1.0 (2026-12-25 revision 149c31e378) +PRISM [aarch64-linux]. The middle of the last 5 rounds of 8. All of them gave the same answers. The numbers of Spinel are of
[202631121326](../202631121326/README.md).

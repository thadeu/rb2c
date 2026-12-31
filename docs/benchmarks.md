# Benchmarks

```bash
make bench
```

It needs Docker, and takes about a minute. Each case runs in its own process, and the number is the median after the first rounds, which are
for the JIT. It stops if two languages do not give the same answer.

| | Ruby | YJIT | naive C | rb2c ext | rb2c binary | Rust | Go |
|---|---|---|---|---|---|---|---|
| primes | 1107.0 ms | 117.3 ms | 2694.0 ms | 40.2 ms | 40.1 ms | 28.5 ms | 24.4 ms |
| mandel | 495.4 ms | 207.2 ms | 1007.1 ms | 15.3 ms | 15.3 ms | 11.6 ms | 10.8 ms |
| pretty | 1275.1 ms | 989.2 ms | | 26.0 ms | 25.1 ms | | |
| fib | 41.4 ms | 5.5 ms | | 4.3 ms | 4.9 ms | 1.1 ms | 1.7 ms |
| loudness | 17.8 ms | 14.4 ms | | 1.8 ms | 1.9 ms | 592 µs | 797 µs |
| bytes | 86.9 ms | 32.6 ms | | 3.0 ms | 3.0 ms | 1.8 ms | 2.0 ms |
| report | 4.8 ms | 4.1 ms | | 4.2 ms | 4.5 ms | | |

2026-12-30, Ruby 4.1.0, Rust 1.92, Go 1.27, Docker on an Apple M5 Pro (arm64), 4 CPUs.

- **naive C** is `bench/naive.c`: the same code, translated word by word, where each `+` is still a call to Ruby. It needs 2694 ms for
  the primes, and Ruby 1107 ms. C is not what makes the code fast. To know the types is.
- **pretty** asks for the same primes with `none?` and `Integer.sqrt`. It beats `primes` because it does not multiply in each turn. Rust and
  Go do not have it, because it would be another program.
- **fib** pays for a look at the stack in each call.
- **loudness** adds floats with the correction of Ruby (Kahan-Babuska). Rust and Go only add them.
- **bytes** is a mask with `setbyte`, and then CRC-32 with a table, for 1 MB. It is what WebSocket and PNG do.
- **report** is JSON, hashes and strings. It stays in Ruby.

## What a normal app calculates

`make shell`, and then `bench/common.sh`. [`common.rb`](../bench/common.rb) is normal Ruby, and the three give the same answers:

| | Ruby | YJIT | rb2c |
|---|---|---|---|
| 100 embeddings of 1536 numbers, cosine | 9.6 ms | 3.0 ms | **407 µs** |
| the nearest of 10,000 places | 1.0 ms | 417 µs | **47 µs** |
| the payment of a loan, 360 months | 1.1 ms | 397 µs | **42 µs** |
| moving average of 5000 prices, 30 days | 4.0 ms | 1.1 ms | **225 µs** |
| two texts of 220 letters, Levenshtein | 4.8 ms | 940 µs | **70 µs** |
| checksum of 300 KB | 9.6 ms | 4.3 ms | **829 µs** |
| an image of 100,000 pixels to grey | 7.2 ms | 1.1 ms | **980 µs** |
| count the words of 200 texts | 424 µs | 416 µs | **404 µs** |

The last one is not faster: `downcase`, `split` and hashes stay in Ruby.

A default or a keyword does not change this. The sum of a list, with one multiplication for each item:

| | Ruby | YJIT | rb2c |
|---|---|---|---|
| `def x(list, by)`, 1000 items | 18.1 µs | 15.2 µs | 1.7 µs |
| `def x(list, by: 1.5)`, 1000 items | 18.2 µs | 15.2 µs | 1.7 µs |
| `def x(list, by: 1.5)`, 20 items | 445 ns | 340 ns | 100 ns |
| `def x(list, by: 1.5)`, one item | 68 ns | 37 ns | 58 ns |

### What it does not help

What is slow here is already in C, or is not a calculation:

| | Ruby | YJIT | rb2c |
|---|---|---|---|
| Sign a PDF of 50 pages, HexaPDF | 5.0 ms | 3.3 ms | 4.6 ms |
| Only its signature, RSA with OpenSSL | 330 µs | 330 µs | 300 µs |
| Make a PDF of 20 pages, HexaPDF | 6.2 ms | 3.4 ms | 6.1 ms |
| A password, bcrypt with cost 10 | 43 ms | 43 ms | 40 ms |
| AES-256 of 10 MB, OpenSSL | 3.7 ms | 3.9 ms | 3.4 ms |

The small differences are noise. The rb2c of this table had YJIT off. Now it is on in a file of rb2c.

## Spinel, version by version

```bash
make calc
```

[Spinel](https://github.com/matz/spinel) of Matz turns a part of Ruby into C, with no CRuby inside. It is the reference for the calculations. Each run
of `make calc` writes a folder in [`bench/calc`](../bench/calc) with its time as the name, so the numbers of each version stay. They have Ruby, YJIT
and ZJIT too.

## The price of an option

```bash
bench/option/run.sh          # build, program and web. Or only one of them
```

It is a Monte Carlo simulation: 64,000 possible years of a stock, day by day, and the mean of what an option pays.
[`option.rb`](../bench/option/option.rb) is normal Ruby, and the Rust and the Go do the same, line by line. Each one is one file, in a Debian
without Ruby, with 4 CPUs. All of them give the same answer, `8.363134263773`.

### The program

The whole process, from its start to its end. The middle of 7 rounds, and one run for Ruby.

| | 1 core | 4 cores |
|---|---|---|
| Go | 480 ms | 127 ms |
| Rust | 518 ms | 137 ms |
| **rb2c** | **533 ms** | **153 ms**, with Ract |
| Ruby, YJIT | 2205 ms | 609 ms, with Ract |
| Ruby | 9139 ms | 2353 ms, with Ract |

### The web server

![A request with 1.3 million calculations. On Puma, 1,091 requests per second with YJIT and 4,191 with rb2c](assets/rb2c.gif)

`ruby bench/video/make.rb` makes it from the numbers below, and also [as a video](assets/rb2c.mp4).

`/price` calculates 100 years for each request, and `/` only answers `ok`. 32 connections of `wrk`.

| | `/price` | p50 | p99 | `/` | Memory |
|---|---|---|---|---|---|
| Go, `net/http` | 4988 req/s | 5.9 ms | 24.0 ms | 453,385 req/s | 8 MB |
| Rust, axum | 4620 req/s | 6.9 ms | 12.1 ms | 469,216 req/s | 2 MB |
| **rb2c, Kino, 4 Ractors** | **4560 req/s** | **7.0 ms** | **8.0 ms** | 333,681 req/s | 59 MB |
| **rb2c, Puma, 4 processes** | **4191 req/s** | **7.4 ms** | **19.1 ms** | 199,351 req/s | 123 MB |
| rb2c, Puma and Ract, 1 process, 16 threads | 2786 req/s | 11.2 ms | 21.8 ms | 63,666 req/s | 141 MB |
| rb2c, Puma, 1 process | 1195 req/s | 26.7 ms | 51.7 ms | 67,493 req/s | 32 MB |
| Ruby and YJIT, Kino, 4 Ractors | 1054 req/s | 30.0 ms | 32.1 ms | 329,282 req/s | 43 MB |
| Ruby and YJIT, Puma, 4 processes | 1091 req/s | 28.9 ms | 57.8 ms | 190,677 req/s | 125 MB |

- **rb2c helps only the route that calculates.** With the same Puma, `/price` goes from 1091 to 4191 req/s, and its p99 from 57.8 to 19.1 ms.
  `/` stays as it is. So does a route that waits for a database or makes HTML.
- **[Kino](https://github.com/yaroslav/kino)** has its network part in Rust, with the same libraries as axum. Its 4 Ractors stay open. It is
  experimental, and an app has to be ready for Ractors.
- **Ract** opens a Ractor for each request here, which costs too much for less than 1 ms of work. It is for one large calculation, as in the
  first table.
- For Go, Rust, Kino with rb2c and the two Puma with 4 processes, `/price` is the middle of three rounds of 5 seconds. The rest is one round
  of 4 seconds, as `run.sh` makes it. A small difference, such as 4560 and 4620 req/s, says nothing.

2026-12-30, Ruby 4.1.0, Puma 8.2.1, Kino 0.8.2, Ract 1.1.0, Rust 1.92, Go 1.27, Docker on an Apple M5 Pro (arm64). The server and `wrk` have
CPUs of their own.

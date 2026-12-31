use std::hint::black_box;
use std::time::Instant;

const LIMIT: i64 = 800_000;
const PIECES: i64 = 16;
const SIDE: i64 = 512;

fn prime(number: i64) -> bool {
    if number < 2 { return false; }
    let mut divisor = 2;
    while divisor * divisor <= number {
        if number % divisor == 0 { return false; }
        divisor += 1;
    }
    true
}

fn primes(piece: i64) -> i64 {
    let size = LIMIT / PIECES;
    (piece * size..piece * size + size).filter(|n| prime(black_box(*n))).count() as i64
}

fn steps(cr: f64, ci: f64) -> i64 {
    let (mut zr, mut zi, mut count) = (0.0, 0.0, 0);
    while count < 100 && zr * zr + zi * zi <= 4.0 {
        (zr, zi) = (zr * zr - zi * zi + cr, 2.0 * zr * zi + ci);
        count += 1;
    }
    count
}

fn mandel(piece: i64) -> i64 {
    let rows = SIDE / PIECES;
    (piece * rows..(piece + 1) * rows).map(|row| {
        let ci = row as f64 * 2.0 / SIDE as f64 - 1.0;
        (0..SIDE).map(|column| steps(column as f64 * 3.0 / SIDE as f64 - 2.0, ci)).sum::<i64>()
    }).sum()
}

fn fib(n: i64) -> i64 { if n < 2 { n } else { fib(n - 1) + fib(n - 2) } }
fn loudness(s: &[f64]) -> f64 { (s.iter().map(|x| x * x).sum::<f64>() / s.len() as f64).sqrt() }

fn table() -> [u32; 256] {
    let mut table = [0u32; 256];
    for i in 0..256u32 {
        let mut v = i;
        for _ in 0..8 { v = if v & 1 == 1 { 0xedb88320 ^ (v >> 1) } else { v >> 1 } }
        table[i as usize] = v;
    }
    table
}

fn mask(text: &[u8]) -> Vec<u8> {
    let key = b"key!";
    text.iter().enumerate().map(|(i, b)| b ^ key[i % 4]).collect()
}

fn crc(text: &[u8], table: &[u32; 256]) -> u32 {
    let mut crc = 0xffffffffu32;
    for b in text { crc = table[((crc ^ *b as u32) & 0xff) as usize] ^ (crc >> 8) }
    crc ^ 0xffffffff
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    if args.len() < 2 { println!("ok"); return; }
    let sound: Vec<f64> = (0..1_000_000).map(|i| (i as f64 / 9.0).sin()).collect();
    let text: Vec<u8> = (0..1_000_000u64).map(|i| (i * i) as u8).collect();
    let table = table();
    for _ in 0..args[2].parse::<i64>().unwrap() {
        let start = Instant::now();
        let answer = match args[1].as_str() {
            "primes" | "pretty" => (0..PIECES).map(primes).sum::<i64>().to_string(),
            "mandel" => (0..PIECES).map(mandel).sum::<i64>().to_string(),
            "fib" => fib(black_box(30)).to_string(),
            "bytes" => crc(&mask(black_box(&text)), &table).to_string(),
            _ => format!("{:.9}", loudness(black_box(&sound))),
        };
        println!("{} {}", start.elapsed().as_secs_f64() * 1000.0, answer);
    }
}

// The same program as option.rb: ./rust 1 4000, ./rust 4 4000, or ./rust web
use axum::{routing::get, Router};
use std::env;
use std::hint::black_box;
use std::thread;

const START: f64 = 100.0;
const STRIKE: f64 = 105.0;
const DAYS: usize = 252;
const DRIFT: f64 = 0.0002;
const RISK: f64 = 0.0126;
const PIECES: usize = 16;
const YEARS: usize = 100;

fn paths(mut seed: i64, count: usize) -> f64 {
    let mut total = 0.0;

    for _ in 0..count {
        let mut price = START;

        for _ in 0..DAYS {
            let mut noise = -6.0;

            for _ in 0..12 {
                seed = seed * 16_807 % 2_147_483_647;
                noise += seed as f64 / 2_147_483_647.0;
            }

            price += price * (DRIFT + RISK * noise);
        }

        if price > STRIKE {
            total += price - STRIKE;
        }
    }

    total
}

fn run(tasks: usize, count: usize) -> String {
    let threads: Vec<_> = (0..tasks)
        .map(|task| {
            thread::spawn(move || {
                (task * PIECES / tasks..(task + 1) * PIECES / tasks)
                    .map(|piece| paths((piece * 7_919 + 1) as i64, count))
                    .collect::<Vec<f64>>()
            })
        })
        .collect();

    let sum = threads
        .into_iter()
        .flat_map(|thread| thread.join().unwrap())
        .fold(0.0, |sum, total| sum + total);

    format!("{:.12}", sum / (PIECES * count) as f64)
}

// black_box: without it, the compiler can keep one answer and not calculate again
async fn price() -> String {
    format!("{:.12}", paths(black_box(1), black_box(YEARS)) / YEARS as f64)
}

#[tokio::main]
async fn web() {
    let app = Router::new().route("/", get(|| async { "ok" })).route("/price", get(price));
    let listener = tokio::net::TcpListener::bind("0.0.0.0:3000").await.unwrap();

    axum::serve(listener, app).await.unwrap();
}

fn main() {
    let args: Vec<String> = env::args().collect();

    if args[1] == "web" {
        return web();
    }

    println!("{}", run(args[1].parse().unwrap(), args[2].parse().unwrap()));
}

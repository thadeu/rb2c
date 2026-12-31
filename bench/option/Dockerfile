# ruby: what builds the files of rb2c, and runs the same code without it. load: what asks the servers.
FROM ruby:4.1 AS ruby

# kino has a part in Rust, and no ready gem for Ruby 4.1 yet
COPY --from=rust:1.101-slim /usr/local/cargo /usr/local/cargo
COPY --from=rust:1.101-slim /usr/local/rustup /usr/local/rustup
ENV CARGO_HOME=/usr/local/cargo RUSTUP_HOME=/usr/local/rustup PATH=/usr/local/cargo/bin:$PATH

RUN apt-get update -qq && apt-get install -y -qq libclang-dev > /dev/null
RUN gem install --no-document ract puma kino:0.8.2

FROM debian:13-slim AS load
RUN apt-get update -qq && apt-get install -y -qq wrk curl > /dev/null

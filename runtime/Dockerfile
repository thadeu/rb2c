# runtime: a CRuby 4.1 with YJIT, as a static library. It goes inside each binary. Built once, and cached.
# dev:     the runtime with the gems of this repository, for `make test`.
# oldest:  the oldest Ruby that rb2c works with, for `make oldest`. It has no static CRuby.
FROM ruby:4.1 AS runtime

ENV RB2C_RUNTIME=/opt/rb2c

RUN set -eux; \
    mkdir -p /opt/rb2c/src; \
    cd /opt/rb2c/src; \
    curl -fsSL "$RUBY_DOWNLOAD_URL" -o ruby.tar.xz; \
    echo "$RUBY_DOWNLOAD_SHA256  ruby.tar.xz" | sha256sum -c; \
    tar -xJf ruby.tar.xz --strip-components=1; \
    rm ruby.tar.xz

ARG JOBS=6

# YJIT is Rust, and only its build needs rustc
RUN set -eu; \
    apt-get update -qq; \
    apt-get install -y -qq --no-install-recommends rustc > /dev/null; \
    cd /opt/rb2c/src; \
    ./configure --prefix=/opt/rb2c/ruby --disable-shared --with-static-linked-ext --disable-install-doc \
      --enable-yjit --disable-zjit --with-out-ext=openssl,psych,fiddle,pty,syslog,readline \
      optflags="-O3 -ffunction-sections -fdata-sections" debugflags="-g0" > /tmp/ruby.log 2>&1 \
      && make -j"$JOBS" >> /tmp/ruby.log 2>&1 \
      && make install >> /tmp/ruby.log 2>&1 \
      || { tail -60 /tmp/ruby.log; exit 1; }; \
    apt-get purge -y -qq --auto-remove rustc > /dev/null; \
    rm -rf /tmp/ruby.log /var/lib/apt/lists/*

WORKDIR /app

FROM runtime AS dev

COPY Gemfile rb2c.gemspec /gems/
COPY lib/rb2c/version.rb /gems/lib/rb2c/version.rb

RUN cd /gems && bundle install --quiet

ENV BUNDLE_GEMFILE=/gems/Gemfile

FROM ruby:4.0 AS oldest

# As in `rb2c build --docker` with an image of Ruby 4.0: rb2c runs from its folder, and there is no Ract
RUN mkdir /gems && cd /gems \
    && printf "source 'https://rubygems.org'\ngem 'prism'\ngem 'rake'\ngem 'rspec'\n" > Gemfile \
    && bundle install --quiet

ENV BUNDLE_GEMFILE=/gems/Gemfile
WORKDIR /app

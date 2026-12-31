# runtime: a CRuby 4.1 without JIT, as a static library. It goes inside each binary. Built once, and cached.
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

RUN set -eu; \
    cd /opt/rb2c/src; \
    ./configure --prefix=/opt/rb2c/ruby --disable-shared --with-static-linked-ext --disable-install-doc \
      --disable-yjit --disable-zjit --with-out-ext=openssl,psych,fiddle,pty,syslog,readline \
      optflags="-O3 -ffunction-sections -fdata-sections" debugflags="-g0" > /tmp/ruby.log 2>&1 \
      && make -j"$JOBS" >> /tmp/ruby.log 2>&1 \
      && make install >> /tmp/ruby.log 2>&1 \
      || { tail -60 /tmp/ruby.log; exit 1; }; \
    rm /tmp/ruby.log

WORKDIR /app

FROM runtime AS dev

COPY Gemfile rb2c.gemspec /gems/
COPY lib/rb2c/version.rb /gems/lib/rb2c/version.rb

RUN cd /gems && bundle install --quiet

ENV BUNDLE_GEMFILE=/gems/Gemfile

FROM ruby:4.0 AS oldest

COPY Gemfile rb2c.gemspec /gems/
COPY lib/rb2c/version.rb /gems/lib/rb2c/version.rb

RUN cd /gems && bundle install --quiet

ENV BUNDLE_GEMFILE=/gems/Gemfile
WORKDIR /app

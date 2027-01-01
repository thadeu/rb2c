# Use with Rails, in production with Docker

rb2c makes **one file** from your Rails app: Ruby, the gems, the libraries and the app. The production image is a small Debian and that file.
There is no Ruby, no Bundler and no gems to install in it.

The app runs already, with another `Dockerfile`? Read [Move a Rails app that is in production](move-a-rails-app.md) too.

- [What you get](#what-you-get)
- [Before you start](#before-you-start)
- [Example 1: `rb2c build`, and a small Dockerfile](#example-1-rb2c-build-and-a-small-dockerfile)
- [Example 2: an app that needs more libraries, such as libvips](#example-2-an-app-that-needs-more-libraries-such-as-libvips)
- [The last part of the Dockerfile](#the-last-part-of-the-dockerfile)
- [Prepare the database](#prepare-the-database)
- [Run](#run)
- [Commands, jobs and console](#commands-jobs-and-console)
- [A new version](#a-new-version)
- [Docker Compose](#docker-compose)
- [When something goes wrong](#when-something-goes-wrong)

> [!WARNING]
> rb2c is an experiment. Try it first with an app that can stop.

## What you get

The same new Rails 8.1 app, with SQLite, Solid Queue and libvips, which is [Example 2](#example-2-an-app-that-needs-more-libraries-such-as-libvips).
Measured on 2026-12-30, on arm64 with 2 CPUs:

| | `Dockerfile` of Rails | With rb2c |
|---|---|---|
| To download | 198 MB | **87 MB** |
| Image on the disk | 747 MB | **253 MB** |
| Files that a container opens when it starts | none | 196 MB |
| From `docker run` to the first answer | 637 ms | 1091 ms |
| Memory after the start | 78 MB | 89 MB |

- The image is smaller, so a deploy moves less. Each **new container** starts about half a second later, because it opens the file first.
- Without libvips, as in Example 1, the download is 64 MB, and the image 208 MB.
- With libvips, and `alpine` in place of Debian, the download is 61 MB, and the image 129 MB.
- **The pages have the same speed.** Only your methods that calculate go to C: see [Is it for you?](../README.md#is-it-for-you)

## Before you start

- **Ruby 4.0 or newer.** Some old versions of gems have no build for it, so update them first.
- **A database for production** in `config/database.yml`. A new Rails 8.1 app has that line as a comment, and stops without it. For SQLite, a
  variable says the folder:

  ```yaml
  production:
    primary:
      <<: *default
      database: <%= ENV.fetch("STORAGE", "storage") %>/production.sqlite3
  ```

  The databases of Solid Queue, Solid Cache and Solid Cable need the same.
- **A place for the uploads.** When Active Storage uses the disk, `config/storage.yml` needs the variable too:

  ```yaml
  local:
    service: Disk
    root: <%= ENV.fetch("STORAGE") { Rails.root.join("storage") } %>
  ```

  Without `STORAGE`, as on your machine, nothing changes. With PostgreSQL and S3, you need none of this. Why:
  [The data is not of the file](apps.md#the-data-is-not-of-the-file).

- **No secret in the image.** The `.dockerignore` of Rails leaves out `config/master.key` and `.env`. Keep those lines. Who has the file of
  rb2c can read all that is inside.

## Example 1: `rb2c build`, and a small Dockerfile

For an app that needs only its gems. You make the file first, on your machine or in the CI, and the image only copies it.

```bash
cd shop

RAILS_ENV=production SECRET_KEY_BASE_DUMMY=1 bin/rails assets:precompile
rb2c audit --fix          # secrets and tests stay out
export BUNDLE_WITHOUT=development:test   # the server does not need these gems
RB2COS=linux rb2c build   # makes the file `shop`, for Linux. On Linux, `rb2c build` is enough
```

This is all of the `Dockerfile`. It takes the place of the one that Rails made:

```dockerfile
FROM debian:13-slim

RUN useradd --uid 1000 --create-home rails && install -d -o rails /data /storage
COPY shop /usr/local/bin/shop

USER rails
ENV RAILS_ENV=production RB2C_DATA=/data STORAGE=/storage
VOLUME /storage
EXPOSE 3000
CMD ["shop", "bin/rails", "server"]
```

```bash
docker build -t shop .
```

- Add `/shop` to `.gitignore`: the file is for the image, and not for git.
- On your own machine, `bin/rails assets:clobber` removes the assets after the build. If not, Rails uses them in development too.
- The file and the image are for the kind of machine that makes them. For a server with x86-64, from a Mac with Apple Silicon:

  ```bash
  RB2COS=linux RB2CARCH=amd64 rb2c build
  docker build --platform linux/amd64 -t shop .
  ```

Now [prepare the database](#prepare-the-database), and [run it](#run).

## Example 2: an app that needs more libraries, such as libvips

Active Storage uses libvips to change the size of images. The gem opens that library by itself, while the app runs, so rb2c cannot see it: you
say its name with `--lib`. A new Rails app has the gem `image_processing` in its `Gemfile`, so it is in this case.

The library has to be where the build runs, so here all of the build is in Docker. You need no Ruby and no rb2c on your machine:

```dockerfile
# syntax=docker/dockerfile:1

# Here are Ruby, gcc, the gems and the libraries. Only one file of it goes to production
FROM ruby:4.1 AS build

COPY --from=ghcr.io/thadeu/rb2c /rb2c /usr/local/bin/rb2c
RUN apt-get update -qq && apt-get install --no-install-recommends -y libvips42

WORKDIR /shop
ENV RAILS_ENV=production BUNDLE_WITHOUT=development:test

COPY Gemfile Gemfile.lock ./
RUN bundle install

COPY . .
RUN SECRET_KEY_BASE_DUMMY=1 bin/rails assets:precompile

RUN rb2c audit
RUN rb2c build -o /out/shop --lib libvips.so.42

# The image of production
FROM debian:13-slim

RUN useradd --uid 1000 --create-home rails && install -d -o rails /data /storage
COPY --from=build /out/shop /usr/local/bin/shop

USER rails
ENV RAILS_ENV=production RB2C_DATA=/data STORAGE=/storage
VOLUME /storage
EXPOSE 3000
CMD ["shop", "bin/rails", "server"]
```

```bash
docker build -t shop .
```

In `FROM ruby:4.1`, write the version of Ruby of your app. rb2c brings libvips and all that it needs, so the last image installs nothing. For
another case:

| The app needs | Do |
|---|---|
| A library that a gem opens by itself, as libvips | Install it in the first part, and add `--lib` with its name. `--lib` can come more than once |
| A library that a gem was compiled with, as `pg` with libpq | Nothing. rb2c finds it |
| A program, such as `ffmpeg` or `psql` | Install it in the **last** part: `RUN apt-get update -qq && apt-get install --no-install-recommends -y ffmpeg` |
| JavaScript with Node | Install Node in the first part. The last one does not need it |

`rb2c audit` stops the build when a secret or a folder for developers would go in. When it does, run `rb2c audit --fix` in the app, or write the
line in `.rb2cignore`.

## The last part of the Dockerfile

It is the same in the two examples:

| Line | Why |
|---|---|
| `RAILS_ENV=production` | the file of rb2c has no environment of its own, as with any Ruby. Without this line, Rails runs in `development` |
| `RB2C_DATA=/data` | where the file opens. This user has to be able to write there |
| `STORAGE=/storage`, and `VOLUME /storage` | what has to stay: SQLite, and the files of Active Storage. Docker keeps it, and your `database.yml` reads the variable |
| `CMD ["shop", "bin/rails", "server"]` | what runs. It is the first process, so Puma gets the signals of Docker, and ends well |

**Do not give a volume to `/data`.** It is the app itself, and in a volume each version would stay there for ever.

With [a `main.rb`](apps.md#with-a-mainrb) in the app, the last line can be only `CMD ["shop"]`.

It can also be `alpine`. There, write `adduser -D -u 1000 rails` in place of `useradd --uid 1000 --create-home rails`.

## Prepare the database

Do this for each new version, before it starts:

```bash
export RAILS_MASTER_KEY=$(cat config/master.key)

docker run --rm -e RAILS_MASTER_KEY -v shop_storage:/storage shop shop bin/rails db:prepare
```

The first `shop` is the image, and the second one is the command. With PostgreSQL or MySQL, pass `-e DATABASE_URL` too.

## Run

```bash
docker run -d --name shop --restart unless-stopped \
  -e RAILS_MASTER_KEY \
  -v shop_storage:/storage \
  -p 3000:3000 \
  shop

curl -i localhost:3000/up
```

- `RAILS_ENV=production` comes from the `Dockerfile`. The log goes to `docker logs shop`.
- `WEB_CONCURRENCY`, `RAILS_MAX_THREADS`, `PORT` and the rest work as in any Rails app. YJIT is on.
  `RUBY_YJIT_ENABLE=0` turns it off, and `config.yjit = false` does not.
- Rails expects HTTPS in front of it, from a proxy such as Caddy, nginx or a load balancer.

### The key of the app

Rails needs a secret key to sign its cookies. It looks for `SECRET_KEY_BASE`, and then in the credentials, that `RAILS_MASTER_KEY` opens. The file
`config/master.key` stays out of the pack, so give one of the two. Without them, Rails stops with `Missing secret_key_base`.

### With Thruster, and the entrypoint of Rails

The `Dockerfile` of Rails prepares the database when the container starts, and uses Thruster for the cache and the compression of the assets. The
same line works here. Put it in place of `CMD`:

```dockerfile
ENV HTTP_PORT=8080
EXPOSE 8080
CMD ["shop", "bin/docker-entrypoint", "./bin/thrust", "./bin/rails", "server"]
```

The port is 8080 because this user is not root. This needs `bash`, which Debian has and Alpine does not. Write `./bin/rails` as
it is here: the script of Rails looks for those words to prepare the database.

### With a disk that is only for reading

```bash
docker run -d --read-only --tmpfs /tmp --tmpfs /data:exec,uid=1000 \
  -e RAILS_MASTER_KEY -v shop_storage:/storage -p 3000:3000 shop
```

`exec` is necessary, because Ruby runs from there. The 196 MB of the app are then in memory.

## Commands, jobs and console

Every command of `bin/`, and of the gems, comes after `shop`. `bundle exec` works too, as in `shop bundle exec sidekiq`:

```bash
docker exec -it shop shop bin/rails console
docker exec shop shop bin/rails runner 'puts User.count'
docker exec shop shop bin/rails db:migrate:status
```

Solid Queue runs in a container of its own, from the same image:

```bash
docker run -d --name shop_jobs --restart unless-stopped \
  -e RAILS_MASTER_KEY -v shop_storage:/storage shop shop bin/jobs
```

For one small server, `-e SOLID_QUEUE_IN_PUMA=1` runs the jobs inside of Puma, and you need no second container.

## A new version

```bash
docker build -t shop .          # in Example 1, after `rb2c build`
docker run --rm -e RAILS_MASTER_KEY -v shop_storage:/storage shop shop bin/rails db:prepare

docker stop shop && docker rm shop
docker run -d --name shop --restart unless-stopped -e RAILS_MASTER_KEY -v shop_storage:/storage -p 3000:3000 shop
```

The volume `shop_storage` keeps the data. `docker stop` lets Puma finish the requests that it has.

When your app writes to another folder, such as `public/uploads`:

1. read its place from a variable in your code, as `ENV.fetch('UPLOADS', 'public/uploads')`;
2. add `/uploads` to the line of `install -d`, so that the folder belongs to the user, and `UPLOADS=/uploads` to `ENV`;
3. give a volume to `/uploads`.

## Docker Compose

```yaml
services:
  web:
    build: .
    image: shop
    restart: unless-stopped
    environment: &environment
      RAILS_MASTER_KEY: ${RAILS_MASTER_KEY:?}
    volumes: &volumes
      - storage:/storage
    ports:
      - "3000:3000"
    depends_on:
      prepare:
        condition: service_completed_successfully

  jobs:
    image: shop
    restart: unless-stopped
    command: ["shop", "bin/jobs"]
    environment: *environment
    volumes: *volumes
    depends_on:
      prepare:
        condition: service_completed_successfully

  prepare:
    image: shop
    command: ["shop", "bin/rails", "db:prepare"]
    environment: *environment
    volumes: *volumes

volumes:
  storage:
```

```bash
docker compose build            # in Example 1, after `rb2c build`
docker compose up -d
```

## When something goes wrong

| You see | Do |
|---|---|
| `the app asks for its gems of development`, or it runs in `development` | Give `RAILS_ENV=production`. The file has no environment of its own |
| `No database file specified` | Give a `database:` to production in `config/database.yml` |
| `there is no main.rb available` | Give the command: `shop bin/rails server`, or write [a `main.rb`](apps.md#with-a-mainrb) |
| The data is not there after a new version | The app wrote it in its own folder. Give `STORAGE`, and read it in `config/database.yml`. The old data is in `/data/versions/ID/app` |
| `Missing secret_key_base` | Give `RAILS_MASTER_KEY` or `SECRET_KEY_BASE`. See [The key of the app](#the-key-of-the-app) |
| `ActiveSupport::MessageEncryptor::InvalidMessage` | `RAILS_MASTER_KEY` is the key of another app |
| `Could not find table`, or a page with an error 500 | [Prepare the database](#prepare-the-database): `shop bin/rails db:prepare` |
| A page with no CSS | `bin/rails assets:precompile` before `rb2c build` |
| `requires the libvips library` | Use [Example 2](#example-2-an-app-that-needs-more-libraries-such-as-libvips) |
| `"/shop": not found`, in `docker build` | Run `rb2c build` before `docker build`, and look for `/shop` in `.dockerignore` |
| `exec format error`, when the container starts | The file is for a Mac. Build it with `RB2COS=linux` |
| `rb2c: cannot make /data/...: Permission denied` | The user of the container cannot write in `/data`, or the volume belongs to root |
| `rb2c: cannot run ...: Permission denied` | The disk of `RB2C_DATA` is mounted with `noexec` |
| `rb2c: there is no command` | It is not in `bin/`, and not in a gem of the `Gemfile` outside of `development` and `test` |
| `ffmpeg` or `psql` is not found | rb2c does not bring programs. Install them in the last image |

More about the file itself, `.rb2cignore` and `--gem`: [One file from a script or an app](apps.md).

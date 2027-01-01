# Move a Rails app that is in production

[Use with Rails](use-with-rails.md) starts from a new app. This page is for one that already runs, with the `Dockerfile` of Rails, a volume with
files, and commands in a deploy tool. It comes from a real app: PostgreSQL, media files on the disk, `ffmpeg`, Solid Queue, Thruster and two cron
jobs.

**What to expect:** a smaller image, and a slower start. Pages have the same speed. Measured on 2027-01-01, on arm64, with a memory limit of 1 GB:

| | `Dockerfile` of Rails | With rb2c |
|---|---|---|
| To download | 382 MB | **273 MB** |
| Image on the disk | 1.37 GB | **874 MB** |
| From `docker run` to the first answer, 2 CPUs | 0.6 s | 1.5 s |
| The same, with half a CPU | 1.2 s | 3.2 s |
| Memory after some requests | 232 MB | 216 MB |

`ffmpeg` and what it brings are in both images. An app without it gains more: see [the numbers of a new app](use-with-rails.md#what-you-get).

Not all of the smaller size comes from rb2c: the old image also had the gems of the tests, because of its `BUNDLE_WITHOUT` ([step 3](#3-change-the-dockerfile)).
The memory is of the first minutes. In production, with rb2c, it went from 223 to 374 MB in the first hour, as the processes of Puma and Solid Queue
grew. We did not measure the old image for that long, so compare yours after one hour.

## The steps

### 1. Find the files that the app writes

The app is inside of the file, and each version opens in a new folder. So what it writes in its own folder is not there after a deploy. Look for it:

```bash
git grep -nE 'Rails\.root|storage/|public/uploads' -- app lib config
```

Each place that has to stay needs a variable. Without it, nothing changes on your machine:

```ruby
MEDIA_PATH = Pathname(ENV["STORAGE"] || Rails.root.join("storage")).join("media")
```

`config/storage.yml` and, with SQLite, `config/database.yml` [need the same](use-with-rails.md#before-you-start).

### 2. Keep the volume where it is

Give `STORAGE` the path that the volume has today, as `/rails/storage`. Then no file moves, the deploy tool needs no change for it, and the old
image still works if you have to go back.

### 3. Change the Dockerfile

Start from [the one of the README](../README.md#production-with-docker). These are the lines that an old `Dockerfile` has in another way:

| In the old one | Now | Why |
|---|---|---|
| `FROM ruby:4.1-slim` | `FROM ruby:4.1`, only for the build | It has gcc and the headers that the gems need. It is not in the last image |
| `BUNDLE_WITHOUT="development"` | `development:test` | A gem of `group :development, :test` stays when you name only one |
| `RUN rm -rf node_modules` | `/node_modules/` in `.rb2cignore` | The last image gets only the file |
| `bootsnap precompile` | nothing | `/tmp/` stays out of the file |
| `ENTRYPOINT ["/rails/bin/docker-entrypoint"]` | `CMD ["shop", "bin/docker-entrypoint", "./bin/thrust", "./bin/rails", "server"]` | There is no `/rails/bin` in the image. The script and Thruster are in the file, and work as before |
| `LD_PRELOAD` with jemalloc | the same line, and `libjemalloc2` in the last part | It works: Puma and the jobs use it. Build and run on the same Debian |

And install in the last part what the image of Ruby gave you, and Debian does not:

- **`ca-certificates`**, when the app calls an `https` address.
- **`curl`**, when a healthcheck uses it.
- **The programs that the app runs**, as `ffmpeg`. Look for them: `git grep -nE 'Open3|system\(|spawn|%x' -- app lib`.

### 4. Put the name of the file before each command

There is no `bin/rails` in the image, so `./bin/rails db:prepare` is now `shop bin/rails db:prepare`. These places are easy to forget, because
nothing fails until they run:

- the release phase, or the step that prepares the database;
- cron jobs, and commands inside of `sh -c "..."`;
- workers and clocks: `shop bundle exec clockwork config/clock.rb`;
- `compose.yml`, the `Makefile`, and the commands that your team knows by heart, as the console.

### 5. Try the change of version, and not only the new one

A new image with an empty database proves little. With the same database and volume:

1. Run the **old** image, and let it write a record and a file.
2. Stop it, and run the **new** one with the limits of production (`--cpus 0.5 -m 1g`).
3. Ask for that file and that page. Run a job, and each cron command once.
4. Stop it with `docker stop`, and read the log: Solid Queue and Puma have to say that they ended.

Build also for the chip of the server. From a Mac with Apple Silicon: `docker build --platform linux/amd64 .`

### 6. Give it time to start

The first answer comes later than before, so look at the healthcheck or the startup probe. 30 seconds is enough for an app of this size. Sometimes
[the disk adds about 5 seconds](gaps.md#the-disk-can-stop-the-start-for-some-seconds).

## After the deploy

- `top` shows `ld.so`, and `ps` shows [the name of the process late in the line](gaps.md#the-name-of-a-process-comes-late). An alarm that looks for
  `puma` at the start needs another way, such as `/up`.
- To go back, put the old image **and** the old commands.

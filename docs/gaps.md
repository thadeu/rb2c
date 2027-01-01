# Gaps

What makes rb2c harder than it has to be for a real app, with what we measured. It is a list for who wants to help. What rb2c cannot do by its
nature is in [Limits](limits.md).

P2 hurts many apps. P3 hurts some. P4 is small. A fix has to keep [the rules of the project](../AGENTS.md#the-rules-of-the-project): a file is only
a program, and rb2c knows nothing of a framework.

| | Gap | Who feels it |
|---|---|---|
| P2 | [Each new container opens the file again](#each-new-container-opens-the-file-again) | every deploy, and every cron job |
| P2 | [Nothing warns about a folder that the app writes](#nothing-warns-about-a-folder-that-the-app-writes) | an app with files on the disk |
| P3 | [The disk can stop the start for some seconds](#the-disk-can-stop-the-start-for-some-seconds) | a container with little memory or a slow disk |
| P3 | [The first boot has no cache of Bootsnap](#the-first-boot-has-no-cache-of-bootsnap) | every Rails app |
| P3 | [The name of a process comes late](#the-name-of-a-process-comes-late) | who looks at `ps`, `top` or an alarm |
| P3 | [A library that a gem opens by itself](#a-library-that-a-gem-opens-by-itself) | an app with libvips |
| P3 | [The gems of the tests go in](#the-gems-of-the-tests-go-in) | who forgets `BUNDLE_WITHOUT` |
| P4 | [No build on Alpine](#no-build-on-alpine) | who starts from `ruby:4.1-alpine` |

The numbers are of one Rails 8.1 app, on arm64, on 2027-01-01. Its file has 64 MB, and opens 8,273 files with 209 MB.

## Each new container opens the file again

| | 2 CPUs | Half a CPU |
|---|---|---|
| To open the file | 0.4 s | 1.1 s |
| The next start in the same container | 13 ms | 15 ms |

The folder `/data` is new in each container, so a cron job that works for one second also pays this. A volume in `/data` is not the answer today:
nobody deletes the old versions there.

**Where:** `lib/rb2c/packer/launcher.c`.

**Today:** `--tmpfs /data:exec,uid=1000` takes the disk out, and the 209 MB count as memory of the container. Another way is to open the file in
`docker build`, with `RUN shop ruby -v` after the `USER` and `ENV` of the last part. To open it then takes 14 ms in each container, and the image goes
from 874 MB to 1.17 GB on the disk.

## Nothing warns about a folder that the app writes

An app that writes in `Rails.root.join("storage")` works on the first day, and its files are not there after the next deploy. It gives no error.
This is the worst one to find late.

**Where:** `lib/rb2c/audit.rb`. An opinion goes there only when it has no false alarms, and here the difficulty is that one: to read `storage/` is
normal, and to write is the problem.

**Today:** [look for it by hand](move-a-rails-app.md#1-find-the-files-that-the-app-writes).

## The disk can stop the start for some seconds

Most starts are as in the table above. But in 3 of 27 containers, one after the other, the first boot of Rails took 5.7 to 7.3 s in place of 0.8 s.
With `/data` in memory, none of 43 did.

The process was in `balance_dirty_pages_ratelimited_flags`: Linux stops who writes until the disk has the data. The launcher writes 209 MB at once,
and then Bootsnap, which writes its cache, waits for that. We saw it on a Mac with Docker, and we did not try a server.

**Today:** give the startup probe 30 seconds, or use `--tmpfs`.

## The first boot has no cache of Bootsnap

`/tmp/` stays out of the file, so the first boot makes the cache again. With half a CPU, `bin/rails runner 1` takes 1.7 s the first time and 1.0 s
the next. With the `Dockerfile` of Rails, which runs `bootsnap precompile`, it takes 0.8 s.

**The difficulty:** the folder of the app has the identity of the version in its path, and it is another one than in the build. We did not look yet
if the cache of the build is good there.

## The name of a process comes late

Puma and Solid Queue write their name in the process, as `puma 8.2.1 (tcp://0.0.0.0:3000)`. In a file of rb2c the name is there, but after the
path of the loader and of the libraries, so `ps` cuts it, and `top` shows `ld.so` for all of them. Puma also says `[app]`, the folder where the file
opened, and not the name of the app.

**Where:** the launcher starts Ruby with the loader that is in the file, and this is why it [runs on Alpine](how-it-works.md). Ruby can change only
its own part of the command line.

**Today:** `ps -eo pid,args -ww | grep -o 'puma.*'`.

## A library that a gem opens by itself

Rails puts `image_processing` in each new `Gemfile`, and then production does not start without `--lib libvips.so.42`, also when the app has no
image. The name of the library is hard to guess.

**Today:** the option, or no `image_processing` in the `Gemfile`.

## The gems of the tests go in

rb2c takes all the groups, because [it does not guess](../README.md#which-gems-go-in). The `Dockerfile` of older Rails apps has
`BUNDLE_WITHOUT="development"`, which keeps RSpec and the others of `group :development, :test`. Nothing says so.

## No build on Alpine

`rb2c build` stops with `only Linux with glibc can make a pack`. The file runs there, and only the build does not.

**Today:** `FROM ruby:4.1 AS build`, and Alpine in the last part.

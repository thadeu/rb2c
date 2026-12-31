/*
 * The start of a packed app. The file is this program, then the files of the app in gzip, then a trailer.
 *
 * The first run opens the files in DATA/versions/ID. Then it runs the Ruby that is there, with the libc and the libraries
 * that are there, so nothing of the machine is needed. A copy without a trailer is `bin/ruby` of the opened folder.
 */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <ftw.h>
#include <limits.h>
#include <pthread.h>
#include <stdarg.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>
#include <zlib.h>

#if defined(RB2C_XZ) && defined(__APPLE__)
#include <compression.h>
#elif defined(RB2C_XZ)
#include <lzma.h>
#endif

#ifdef __APPLE__
#include <mach-o/dyld.h>
#include <mach-o/getsect.h>
#include <mach-o/ldsyms.h>
#endif

#define MAGIC "RB2CPACK"
#define PATH_SIZE 4096
#define ROOM (1 << 20)

/* what: XZ, or 0 */
struct trailer { char id[32], name[64]; uint64_t start, size, what; char magic[8]; };

#define XZ 1

struct source {
  FILE *file;
  uint64_t left;
  bool xz;
  z_stream z;
#if defined(RB2C_XZ) && defined(__APPLE__)
  compression_stream x;
#elif defined(RB2C_XZ)
  lzma_stream x;
#endif
  unsigned char in[ROOM], out[ROOM];
  size_t at, filled;
};

/*
 * A person who waits sees a ball, and for how long. It starts late, so a small app shows nothing. A file or a log gets
 * nothing.
 */
#define CLEAR "\r\033[K"

static struct {
  pthread_t thread;
  pthread_mutex_t lock;
  pthread_cond_t end;
  const char *name;
  bool on, drawn, over;
} ball = { .lock = PTHREAD_MUTEX_INITIALIZER, .end = PTHREAD_COND_INITIALIZER };

static void *turn(void *unused)
{
  static const char *const parts[] = { "◐", "◓", "◑", "◒" };

  (void)unused;
  pthread_mutex_lock(&ball.lock);

  for (int tick = 0; !ball.over; tick++) {
    struct timespec until;

    if (tick >= 3) {
      fprintf(stderr, CLEAR "\033[33m%s\033[0m opening %s \033[90m%d.%ds\033[0m",
              parts[tick % 4], ball.name, tick / 10, tick % 10);
      ball.drawn = true;
    }

    clock_gettime(CLOCK_REALTIME, &until);
    until.tv_nsec += 100000000;

    if (until.tv_nsec >= 1000000000) {
      until.tv_sec++;
      until.tv_nsec -= 1000000000;
    }

    pthread_cond_timedwait(&ball.end, &ball.lock, &until);
  }

  if (ball.drawn) fprintf(stderr, CLEAR);

  pthread_mutex_unlock(&ball.lock);

  return NULL;
}

static void start_ball(const char *name)
{
  const char *terminal = getenv("TERM");

  if (!isatty(STDERR_FILENO) || getenv("NO_COLOR") || (terminal && strcmp(terminal, "dumb") == 0)) return;

  ball.name = name;
  ball.on = pthread_create(&ball.thread, NULL, turn, NULL) == 0;
}

static void end_ball(void)
{
  if (!ball.on) return;

  pthread_mutex_lock(&ball.lock);
  ball.over = true;
  pthread_cond_signal(&ball.end);
  pthread_mutex_unlock(&ball.lock);
  pthread_join(ball.thread, NULL);
  ball.on = false;
}

static void stop(const char *format, ...)
{
  va_list list;

  end_ball();

  va_start(list, format);
  fprintf(stderr, "rb2c: ");
  vfprintf(stderr, format, list);
  fprintf(stderr, "\n");
  va_end(list);

  exit(1);
}

static void join(char *out, const char *format, ...)
{
  va_list list;
  int size;

  va_start(list, format);
  size = vsnprintf(out, PATH_SIZE, format, list);
  va_end(list);

  if (size >= PATH_SIZE) stop("a path is too long");
}

/* mkdir -p, for the owner only: nobody else can change what will run. */
static void folder(const char *path)
{
  char part[PATH_SIZE];
  char *at;

  join(part, "%s", path);

  for (at = part + 1; *at; at++) {
    if (*at != '/') continue;

    *at = 0;
    mkdir(part, 0700);
    *at = '/';
  }

  if (mkdir(part, 0700) != 0 && errno != EEXIST) stop("cannot make %s: %s", part, strerror(errno));
}

#ifdef RB2C_XZ
/* The same as inflate for xz. `z` has the places, so the two are one thing for the rest. The system of Apple reads xz. */
static bool open_xz(struct source *s)
{
#ifdef __APPLE__
  return compression_stream_init(&s->x, COMPRESSION_STREAM_DECODE, COMPRESSION_LZMA) == COMPRESSION_STATUS_OK;
#else
  s->x = (lzma_stream)LZMA_STREAM_INIT;

  return lzma_stream_decoder(&s->x, UINT64_MAX, 0) == LZMA_OK;
#endif
}

static bool read_xz(struct source *s)
{
  bool well, end;

#ifdef __APPLE__
  compression_status state;

  s->x.src_ptr = s->z.next_in;
  s->x.src_size = s->z.avail_in;
  s->x.dst_ptr = s->z.next_out;
  s->x.dst_size = s->z.avail_out;
  state = compression_stream_process(&s->x, 0);
  s->z.next_in = (unsigned char *)s->x.src_ptr;
  s->z.avail_in = s->x.src_size;
  s->z.next_out = s->x.dst_ptr;
  s->z.avail_out = s->x.dst_size;
  end = state == COMPRESSION_STATUS_END;
  well = end || state == COMPRESSION_STATUS_OK;

  if (end) compression_stream_destroy(&s->x);
#else
  lzma_ret state;

  s->x.next_in = s->z.next_in;
  s->x.avail_in = s->z.avail_in;
  s->x.next_out = s->z.next_out;
  s->x.avail_out = s->z.avail_out;
  state = lzma_code(&s->x, LZMA_RUN);
  s->z.next_in = (unsigned char *)s->x.next_in;
  s->z.avail_in = s->x.avail_in;
  s->z.next_out = s->x.next_out;
  s->z.avail_out = s->x.avail_out;
  end = state == LZMA_STREAM_END;
  well = end || state == LZMA_OK;

  if (end) lzma_end(&s->x);
#endif

  return well && (!end || open_xz(s));
}
#else
static bool open_xz(struct source *s) { (void)s; return false; }
static bool read_xz(struct source *s) { (void)s; return false; }
#endif

/* The next bytes of the archive. It has many parts, one after the other. */
static void fill(struct source *s)
{
  int state;

  s->at = 0;
  s->z.next_out = s->out;
  s->z.avail_out = ROOM;

  while (s->z.avail_out > 0) {
    if (s->z.avail_in == 0 && s->left > 0) {
      size_t want = s->left < ROOM ? s->left : ROOM;

      if (fread(s->in, 1, want, s->file) != want) stop("the file is not complete");

      s->left -= want;
      s->z.next_in = s->in;
      s->z.avail_in = want;
    }

    if (s->z.avail_in == 0) break;

    if (s->xz) {
      if (!read_xz(s)) stop("the file is damaged");

      continue;
    }

    state = inflate(&s->z, Z_NO_FLUSH);

    if (state == Z_STREAM_END) inflateReset(&s->z);
    else if (state != Z_OK) stop("the file is damaged");
  }

  s->filled = ROOM - s->z.avail_out;

  if (s->filled == 0) stop("the file ends too soon");
}

static void take(struct source *s, char *to, size_t size)
{
  while (size > 0) {
    size_t part;

    if (s->at == s->filled) fill(s);

    part = s->filled - s->at < size ? s->filled - s->at : size;
    memcpy(to, s->out + s->at, part);
    s->at += part;
    to += part;
    size -= part;
  }
}

/*
 * The gems of an app can have 50,000 small files, and the time goes to make each one. So one thread reads the archive, and
 * these write. A folder is always made before its files are in the list.
 */
#define WRITERS 4
#define SMALL (1 << 20)
#define WAITING (32 << 20)

struct file { struct file *next; size_t size; int mode; char *path; char data[]; };

static struct {
  pthread_t threads[WRITERS];
  pthread_mutex_t lock;
  pthread_cond_t more, room;
  struct file *first, *last;
  size_t waiting;
  bool end;
} writers = { .lock = PTHREAD_MUTEX_INITIALIZER, .more = PTHREAD_COND_INITIALIZER, .room = PTHREAD_COND_INITIALIZER };

static int make_file(const char *path, int mode)
{
  int fd = open(path, O_WRONLY | O_CREAT | O_EXCL, mode);

  if (fd < 0) stop("cannot write %s: %s", path, strerror(errno));

  return fd;
}

static void *write_files(void *unused)
{
  (void)unused;

  for (;;) {
    struct file *file;
    int fd;

    pthread_mutex_lock(&writers.lock);

    while (!writers.first && !writers.end) pthread_cond_wait(&writers.more, &writers.lock);

    file = writers.first;

    if (file) {
      writers.first = file->next;
      writers.waiting -= file->size;
      pthread_cond_signal(&writers.room);
    }

    pthread_mutex_unlock(&writers.lock);

    if (!file) return NULL;

    fd = make_file(file->path, file->mode);

    if (write(fd, file->data, file->size) != (ssize_t)file->size || close(fd) != 0) {
      stop("cannot write %s: %s", file->path, strerror(errno));
    }

    free(file);
  }
}

static void start_writers(void)
{
  for (int i = 0; i < WRITERS; i++) {
    if (pthread_create(&writers.threads[i], NULL, write_files, NULL) != 0) stop("cannot start a thread");
  }
}

static void end_writers(void)
{
  pthread_mutex_lock(&writers.lock);
  writers.end = true;
  pthread_cond_broadcast(&writers.more);
  pthread_mutex_unlock(&writers.lock);

  for (int i = 0; i < WRITERS; i++) pthread_join(writers.threads[i], NULL);
}

static void give_file(struct source *s, const char *path, size_t size, int mode)
{
  struct file *file = malloc(sizeof(*file) + size + strlen(path) + 1);

  if (!file) stop("no memory");

  file->next = NULL;
  file->size = size;
  file->mode = mode;
  file->path = file->data + size;
  strcpy(file->path, path);
  take(s, file->data, size);

  pthread_mutex_lock(&writers.lock);

  while (writers.waiting > WAITING) pthread_cond_wait(&writers.room, &writers.lock);

  if (writers.first) writers.last->next = file;
  else writers.first = file;

  writers.last = file;
  writers.waiting += size;
  pthread_cond_signal(&writers.more);
  pthread_mutex_unlock(&writers.lock);
}

static void copy_file(struct source *s, const char *path, uint64_t size, int mode)
{
  int fd;

  if (size <= SMALL) {
    give_file(s, path, size, mode);
    return;
  }

  fd = make_file(path, mode);

  while (size > 0) {
    size_t part;

    if (s->at == s->filled) fill(s);

    part = s->filled - s->at < size ? s->filled - s->at : size;

    if (write(fd, s->out + s->at, part) != (ssize_t)part) stop("cannot write %s: %s", path, strerror(errno));

    s->at += part;
    size -= part;
  }

  if (close(fd) != 0) stop("cannot write %s: %s", path, strerror(errno));
}

/* Each item is a type, a mode, the size of the path and the size of what comes after it. */
static void open_files(struct source *s, const char *root)
{
  char path[PATH_SIZE], name[PATH_SIZE], target[PATH_SIZE];

  for (;;) {
    uint32_t head[3];
    uint64_t size;

    take(s, (char *)head, sizeof(head));

    if (head[0] == 'e') return;

    take(s, (char *)&size, sizeof(size));

    if (head[2] >= PATH_SIZE) stop("the file is damaged");

    take(s, name, head[2]);
    name[head[2]] = 0;

    /* Bytes that changed can still be a correct gzip, but they are not a name */
    if (head[0] != 'd' && head[0] != 'l' && head[0] != 'f') stop("the file is damaged");

    if (!name[0] || strlen(name) != head[2]) stop("the file is damaged");

    join(path, "%s/%s", root, name);

    if (head[0] == 'd') {
      if (mkdir(path, 0700) != 0 && errno != EEXIST) stop("cannot make %s: %s", path, strerror(errno));
    }
    else if (head[0] == 'l') {
      if (size >= PATH_SIZE) stop("the file is damaged");

      take(s, target, size);
      target[size] = 0;

      if (symlink(target, path) != 0) stop("cannot make %s: %s", path, strerror(errno));
    }
    else copy_file(s, path, size, head[1]);
  }
}

static int erase(const char *path, const struct stat *stat, int type, struct FTW *ftw)
{
  (void)stat;
  (void)type;
  (void)ftw;

  return remove(path);
}

static void first_run(FILE *file, long begin, const struct trailer *t, const char *data, const char *root)
{
  char part[PATH_SIZE], name[PATH_SIZE];
  struct source *s;
  int lock;

  join(part, "%s/versions", data);
  folder(part);

  /* One opens the files, and the others wait. The lock ends with the process, also when it is killed */
  join(name, "%s/lock", data);
  lock = open(name, O_RDWR | O_CREAT | O_CLOEXEC, 0600);

  if (lock < 0 || flock(lock, LOCK_EX) != 0) stop("cannot lock %s: %s", name, strerror(errno));

  if (access(root, F_OK) == 0) {
    close(lock);
    return;
  }

  /* What a first run that did not end left there */
  join(part, "%s/versions/.%.32s", data, t->id);
  nftw(part, erase, 16, FTW_DEPTH | FTW_PHYS);
  folder(part);

  s = calloc(1, sizeof(*s));

  if (!s || inflateInit2(&s->z, 15 + 16) != Z_OK) stop("no memory");

  fseek(file, (long)(begin + t->start), SEEK_SET);
  s->file = file;
  s->left = t->size;
  s->xz = t->what & XZ;

  if (s->xz && !open_xz(s)) stop("this program cannot read xz");

  start_writers();
  open_files(s, part);
  end_writers();
  inflateEnd(&s->z);
  free(s);

  if (rename(part, root) != 0) stop("cannot make %s: %s", root, strerror(errno));

  close(lock);
}

static void data_folder(const struct trailer *t, char *out)
{
  char here[PATH_SIZE];
  const char *asked = getenv("RB2C_DATA"), *cache = getenv("XDG_CACHE_HOME"), *home = getenv("HOME");

  if (!getcwd(here, sizeof(here))) stop("cannot read the current folder");

  if (asked && asked[0] == '/') join(out, "%s", asked);
  else if (asked && asked[0]) join(out, "%s/%s", here, asked);
  else if (cache && cache[0] == '/') join(out, "%s/rb2c/%s", cache, t->name);
  else if (home && home[0] == '/' && access(home, W_OK) == 0) join(out, "%s/.cache/rb2c/%s", home, t->name);
  else join(out, "/tmp/rb2c-%d/%s", (int)getuid(), t->name);
}

/* A program can need the value from before the pack, such as rb2c itself, which runs the Ruby of the machine. */
static void keep(const char *key, const char *old)
{
  char name[PATH_SIZE];

  join(name, "RB2C_WAS_%s", key);

  if (old) setenv(name, old, 1);
  else unsetenv(name);
}

/* Puts `value` before what the variable has now, and only once. */
static void put_first(char *value, const char *old, char mark)
{
  size_t size = strlen(value);
  const char *at = old, *found;
  char *to = value + size;

  while (*at) {
    found = strstr(at, value);

    if (found != at) {
      size_t part = strcspn(at, (char[]){mark, 0});

      if (to + part + 2 > value + PATH_SIZE * 2) stop("a variable is too long");

      *to++ = mark;
      memcpy(to, at, part);
      to += part;
      at += part;
    }
    else at += strnlen(value, size);

    if (*at == mark) at++;
  }

  *to = 0;
}

/*
 * The lines of the file `env`: KEY=value always, KEY?=value only when it has none, KEY+=value before the one it has.
 * KEY!= takes it away. KEY:=value and KEY-=value forget what it had outside of the pack, and keep what a program of the
 * pack adds to it. The first is a list with `:`, and the second a list with spaces.
 */
static void set_env(const char *root)
{
  char path[PATH_SIZE], line[PATH_SIZE], value[PATH_SIZE * 2];
  const char *now = getenv("RB2C_ROOT");
  int again = now && strcmp(now, root) == 0;
  FILE *file;

  join(path, "%s/env", root);
  file = fopen(path, "r");

  if (!file) stop("cannot read %s", path);

  while (fgets(line, sizeof(line), file)) {
    char *equal = strchr(line, '='), *from, *to = value, kind;
    const char *old;

    if (!equal || equal == line) continue;

    line[strcspn(line, "\n")] = 0;
    kind = equal[-1];
    equal[strchr("?+:-!", kind) ? -1 : 0] = 0;
    old = getenv(line);

    if (kind == '?' && old) continue;

    /* Not for the app, whatever the machine has */
    if (kind == '!') {
      if (!again) keep(line, old);

      unsetenv(line);
      continue;
    }

    for (from = equal + 1; *from && to < value + PATH_SIZE; ) {
      if (strncmp(from, "$ROOT", 5) == 0) {
        to += snprintf(to, PATH_SIZE, "%s", root);
        from += 5;
      }
      else *to++ = *from++;
    }

    *to = 0;

    if (old && old[0] && (kind == '+' || (again && strchr(":-", kind)))) put_first(value, old, kind == '-' ? ' ' : ':');

    if (!again) keep(line, old);

    setenv(line, value, 1);
  }

  fclose(file);
}

/* RB2CMAXPROCS is the GOMAXPROCS of Go. Ruby has a name for it: how many Ractors run at the same time. */
static void limit(void)
{
  const char *most = getenv("RB2CMAXPROCS");

  if (most && most[0]) setenv("RUBY_MAX_CPU", most, 1);
}

/* On Linux, the loader of the pack starts Ruby, with the libraries of the pack. On a Mac, each file says where they are. */
static void run(const char *root, const char *script, int argc, char **argv)
{
  char ruby[PATH_SIZE], start[PATH_SIZE], name[PATH_SIZE];
  char **list = calloc(argc + 10, sizeof(char *));
  const char *program = ruby;
  int i, count = 0;

  /* The variable RUBYOPT is a list with spaces, and Ruby has no way to write one in a path */
  if (strchr(root, ' ')) stop("%s has a space, and Ruby cannot start there. Set RB2C_DATA to another folder", root);

  join(ruby, "%s/ruby/bin/ruby", root);
  join(name, "%s/bin/ruby", root);

#ifndef __APPLE__
  char loader[PATH_SIZE], libraries[PATH_SIZE];

  join(loader, "%s/lib/ld.so", root);
  join(libraries, "%s/ruby/lib:%s/lib", root, root);
  program = loader;

  list[count++] = loader;
  list[count++] = "--library-path";
  list[count++] = libraries;
  list[count++] = "--argv0";
#endif

  list[count++] = name;

#ifndef __APPLE__
  list[count++] = ruby;
#endif

  if (script) {
    join(start, "%s/%s", root, script);
    list[count++] = start;

    /* The name that the person wrote, for the help of start.rb */
    setenv("RB2C_NAME", argv[0], 1);
  }

  for (i = 1; i < argc; i++) list[count++] = argv[i];

  set_env(root);
  limit();
  setenv("RB2C_ROOT", root, 1);
  execv(program, list);

  stop("cannot run %s: %s", program, strerror(errno));
}

/* The path of this program. */
static void find_me(char *me)
{
#ifdef __APPLE__
  char path[PATH_SIZE];
  uint32_t size = sizeof(path);

  if (_NSGetExecutablePath(path, &size) != 0 || !realpath(path, me)) stop("cannot find this program");
#else
  ssize_t size = readlink("/proc/self/exe", me, PATH_SIZE - 1);

  if (size < 0) stop("cannot read /proc/self/exe");

  me[size] = 0;
#endif
}

/* Reads the trailer, and says where the pack starts: it is a part of the program on a Mac, and its end on Linux. */
static bool find_pack(FILE *file, struct trailer *t, long *begin)
{
  long end;

#ifdef __APPLE__
  const struct section_64 *part = getsectbynamefromheader_64(&_mh_execute_header, "__RB2C", "__pack");

  if (!part) return false;

  *begin = part->offset;
  end = *begin + (long)part->size;
#else
  *begin = 0;

  if (fseek(file, 0, SEEK_END) != 0) return false;

  end = ftell(file);
#endif

  if (fseek(file, end - (long)sizeof(*t), SEEK_SET) != 0 || fread(t, sizeof(*t), 1, file) != 1) return false;

  return memcmp(t->magic, MAGIC, sizeof(t->magic)) == 0;
}

int main(int argc, char **argv)
{
  char me[PATH_SIZE], data[PATH_SIZE], root[PATH_SIZE], real[PATH_SIZE];
  struct trailer t;
  long begin;
  FILE *file;

  find_me(me);
  file = fopen(me, "rb");

  if (!file) stop("cannot read %s", me);

  if (!find_pack(file, &t, &begin)) {
    *strrchr(me, '/') = 0;
    *strrchr(me, '/') = 0;
    run(me, NULL, argc, argv);
  }

  data_folder(&t, data);
  join(root, "%s/versions/%.32s", data, t.id);

  if (access(root, F_OK) != 0) {
    t.name[sizeof(t.name) - 1] = 0;
    start_ball(t.name);
    first_run(file, begin, &t, data, root);
    end_ball();
  }

  fclose(file);

  /* Ruby compares paths, so a home that is a link has to have one name */
  if (!realpath(root, real)) stop("cannot read %s: %s", root, strerror(errno));

  run(real, "start.rb", argc, argv);
}

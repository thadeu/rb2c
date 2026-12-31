/* The lists that the C makes. Ruby keeps an object for each item, and here the numbers are one after the other. No Ruby
 * code sees them: a list becomes a normal Array at the `return`. The GC of Ruby takes care of their memory. */

union rb2c_item { int64_t i; double f; VALUE v; };

struct rb2c_raw { int64_t size, room; union rb2c_item *items, own[]; };

/* With this many items or less, they are inside of the object, and there is no malloc. */
#define RB2C_SMALL 8

/* The size can be a wrong one, or of a loop that stops before the end. The rest comes when it is needed. */
#define RB2C_FIRST (INT64_C(1) << 20)

/* The C has to know the object until its end. If not, it may keep only a place inside, which the GC does not see. */
#define RB2C_HOLD(value) __asm__ volatile("" : : "r"(value))

#ifndef RUBY_TYPED_THREAD_SAFE_FREE
#define RUBY_TYPED_THREAD_SAFE_FREE RUBY_TYPED_FREE_IMMEDIATELY
#endif

static void rb2c_free(void *data)
{
  struct rb2c_raw *raw = data;

  if (raw->items != raw->own) xfree(raw->items);
}

static size_t rb2c_memory(const void *data)
{
  const struct rb2c_raw *raw = data;

  return raw->items == raw->own ? 0 : raw->room * sizeof(union rb2c_item);
}

static void rb2c_mark(void *data)
{
  struct rb2c_raw *raw = data;
  int64_t i;

  for (i = 0; i < raw->size; i++) rb_gc_mark(raw->items[i].v);
}

#define RB2C_FLAGS (RUBY_TYPED_FREE_IMMEDIATELY | RUBY_TYPED_THREAD_SAFE_FREE | RUBY_TYPED_EMBEDDABLE)

static const rb_data_type_t rb2c_numbers = {"rb2c/numbers", {0, rb2c_free, rb2c_memory}, 0, 0, RB2C_FLAGS};
static const rb_data_type_t rb2c_rows = {"rb2c/rows", {rb2c_mark, rb2c_free, rb2c_memory}, 0, 0, RB2C_FLAGS};

/* The struct is always inside of the object. RTYPEDDATA_GET_DATA would look at that for each item, so this goes straight
 * to its place, and `rb2c_check_lists` says at the start if this Ruby has it in another one. */
static inline struct rb2c_raw *rb2c_raw(VALUE list)
{
#if RUBY_API_VERSION_MAJOR > 4 || RUBY_API_VERSION_MINOR > 0
  return (struct rb2c_raw *)&RTYPEDDATA(list)->data;
#else
  return RTYPEDDATA_GET_DATA(list);
#endif
}

static VALUE rb2c_new(const rb_data_type_t *type, int64_t room)
{
  bool small = room <= RB2C_SMALL;
  VALUE list = rb_data_typed_object_zalloc(0, sizeof(struct rb2c_raw) + (small ? RB2C_SMALL * 8 : 0), type);
  struct rb2c_raw *raw = rb2c_raw(list);

  raw->items = raw->own;
  raw->room = small ? RB2C_SMALL : 0;

  if (!small) {
    if (room > RB2C_FIRST) room = RB2C_FIRST;

    raw->items = ALLOC_N(union rb2c_item, room);
    raw->room = room;
  }

  RB_GC_GUARD(list);

  return list;
}

static void rb2c_more(struct rb2c_raw *raw)
{
  int64_t room = raw->room * 2;

  if (raw->items == raw->own) {
    union rb2c_item *items = ALLOC_N(union rb2c_item, room);

    memcpy(items, raw->own, raw->size * sizeof(*items));
    raw->items = items;
  }
  else REALLOC_N(raw->items, union rb2c_item, room);

  raw->room = room;
}

static inline void rb2c_give(VALUE list, union rb2c_item item)
{
  struct rb2c_raw *raw = rb2c_raw(list);

  if (RB_UNLIKELY(raw->size == raw->room)) {
    rb2c_more(raw);
    RB2C_HOLD(list);
  }

  raw->items[raw->size++] = item;
}

/* list.dup, and one part of each_slice */
static VALUE rb2c_part(const rb_data_type_t *type, VALUE list, int64_t from, int64_t count)
{
  int64_t rest = rb2c_raw(list)->size - from;
  VALUE copy;

  if (count > rest) count = rest;

  copy = rb2c_new(type, count);

  /* The first room has an end */
  while (rb2c_raw(copy)->room < count) rb2c_more(rb2c_raw(copy));

  memcpy(rb2c_raw(copy)->items, rb2c_raw(list)->items + from, count * sizeof(union rb2c_item));
  rb2c_raw(copy)->size = count;
  RB_GC_GUARD(list);
  RB_GC_GUARD(copy);

  return copy;
}

/* A list of the user, as one of the C. false when an item has another type. */
static bool rb2c_open(VALUE list, bool ints, VALUE *out)
{
  VALUE copy = rb2c_new(&rb2c_numbers, RARRAY_LEN(list));
  long i;

  for (i = 0; i < RARRAY_LEN(list); i++) {
    VALUE value = RARRAY_AREF(list, i);

    if (ints ? !FIXNUM_P(value) : !RB_FLOAT_TYPE_P(value)) return false;

    rb2c_give(copy, ints ? (union rb2c_item){.i = FIX2LONG(value)} : (union rb2c_item){.f = RFLOAT_VALUE(value)});
  }

  *out = copy;

  return true;
}

static void rb2c_check_lists(void)
{
  VALUE list = rb2c_new(&rb2c_numbers, 0);

  if ((void *)rb2c_raw(list) != RTYPEDDATA_GET_DATA(list)) rb_raise(rb_eLoadError, "rb2c does not know the objects of this Ruby");
}

/* The Array that Ruby gets. `kind` is i, f or b. */
static VALUE rb2c_box(VALUE list, char kind)
{
  int64_t i, size = rb2c_raw(list)->size;
  VALUE out = rb_ary_new_capa(size);

  for (i = 0; i < size; i++) {
    union rb2c_item item = rb2c_raw(list)->items[i];

    rb_ary_push(out, kind == 'i' ? LL2NUM(item.i) : kind == 'f' ? DBL2NUM(item.f) : item.i ? Qtrue : Qfalse);
  }

  RB_GC_GUARD(list);

  return out;
}

/* Two places can have the same list, and then a change of one is a change of the other. */
static VALUE rb2c_box_rows(VALUE list, char kind)
{
  int64_t i, size = rb2c_raw(list)->size;
  VALUE out = rb_ary_new_capa(size), seen = rb_hash_new();

  for (i = 0; i < size; i++) {
    VALUE row = rb2c_raw(list)->items[i].v, key = ST2FIX(row >> 3), known = rb_hash_lookup2(seen, key, Qundef);

    if (known == Qundef) {
      known = rb2c_box(row, kind);
      rb_hash_aset(seen, key, known);
    }

    rb_ary_push(out, known);
  }

  RB_GC_GUARD(list);

  return out;
}

/* A row of a list of the user. Its items are looked at one by one. */
static inline bool rb2c_row(VALUE v)
{
  return RB_TYPE_P(v, T_ARRAY) && RBASIC_CLASS(v) == rb_cArray;
}

static inline bool rb2c_table(VALUE v, bool ints)
{
  return rb2c_row(v) && RARRAY_LEN(v) > 0 && rb2c_list(RARRAY_AREF(v, 0), ints);
}

static inline bool rb2c_load_int_rows(VALUE v, VALUE *out)
{
  *out = v;

  return rb2c_table(v, true);
}

static inline bool rb2c_load_float_rows(VALUE v, VALUE *out)
{
  *out = v;

  return rb2c_table(v, false);
}

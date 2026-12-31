/* What comes from Ruby: instance variables, constants and strings. */

/* What the C changed in the strings of the user, to put it back when it gives up. Each string has 3 items in `strings`:
 * the string, its notes, and whether the notes are a copy of all of it. */
struct rb2c_run {
  VALUE strings, now, log;
  int64_t *at;
  long used, size, place;
  bool whole;
};

static rb_ractor_local_key_t rb2c_main;

/* From another Ractor, only Ruby knows if it can read a variable of a class. */
static inline VALUE rb2c_ivar(VALUE self, ID name)
{
  if (RB_TYPE_P(self, T_CLASS) || RB_TYPE_P(self, T_MODULE)) return Qundef;

  return rb_ivar_get(self, name);
}

/* Runs no Ruby code: a constant that would load a file is not there yet. */
static VALUE rb2c_find_const(const char *path)
{
  VALUE at = rb_cObject;

  while (*path) {
    const char *end = strstr(path, "::");
    long size = end ? end - path : (long)strlen(path);
    ID name = rb_intern2(path, size);

    if (!RB_TYPE_P(at, T_CLASS) && !RB_TYPE_P(at, T_MODULE)) return Qundef;

    if (!rb_const_defined_at(at, name) || RTEST(rb_autoload_p(at, name))) return Qundef;

    at = rb_const_get_at(at, name);
    path += end ? size + 2 : size;
  }

  return at;
}

static VALUE rb2c_const(int index)
{
  VALUE value = constants[index].value;

  if (RB_LIKELY(value) && RB_LIKELY(RB_SPECIAL_CONST_P(value) || rb_ractor_shareable_p(value))) return value;

  /* The rest is only for the main Ractor. In another one, Ruby raises */
  if (!RTEST(rb_ractor_local_storage_value(rb2c_main))) return Qundef;

  if (!value) {
    value = rb2c_find_const(constants[index].path);

    if (value != Qundef) constants[index].value = value;
  }

  return value;
}

static inline bool rb2c_text(VALUE v)
{
  return RB_TYPE_P(v, T_STRING) && RBASIC_CLASS(v) == rb_cString;
}

/* false when the value has another type now. */
static inline bool rb2c_load_int(VALUE v, int64_t *out)
{
  if (!FIXNUM_P(v)) return false;

  *out = FIX2LONG(v);

  return true;
}

static inline bool rb2c_load_float(VALUE v, double *out)
{
  if (!RB_FLOAT_TYPE_P(v)) return false;

  *out = RFLOAT_VALUE(v);

  return true;
}

static inline bool rb2c_load_ints(VALUE v, VALUE *out)
{
  *out = v;

  return rb2c_list(v, true);
}

static inline bool rb2c_load_floats(VALUE v, VALUE *out)
{
  *out = v;

  return rb2c_list(v, false);
}

static inline bool rb2c_load_str(VALUE v, VALUE *out)
{
  *out = v;

  return rb2c_text(v);
}

static inline bool rb2c_load_nil(VALUE v, char *out)
{
  *out = 0;

  return NIL_P(v);
}

static inline bool rb2c_byte(VALUE s, int64_t i, int64_t *out)
{
  long size = RSTRING_LEN(s);

  if (i < 0) i += size;

  /* nil */
  if (i < 0 || i >= size) return false;

  *out = (uint8_t)RSTRING_PTR(s)[i];

  return true;
}

static void rb2c_put_back(char *bytes, long size, const int64_t *notes, long count)
{
  while (count-- > 0) {
    int64_t place = notes[count] >> 8;

    if (place < size) bytes[place] = (char)(notes[count] & 0xff);
  }
}

static void rb2c_more_notes(struct rb2c_run *run, VALUE s)
{
  long size = RSTRING_LEN(s);

  rb_str_set_len(run->log, run->used * 8);

  /* When the notes are larger than the string, a copy of how it was is better */
  if (run->used * 8 >= size) {
    VALUE copy = rb_str_new(RSTRING_PTR(s), size);

    rb2c_put_back(RSTRING_PTR(copy), size, run->at, run->used);
    rb_ary_store(run->strings, run->place + 1, copy);
    rb_ary_store(run->strings, run->place + 2, Qtrue);
    run->log = copy;
    run->whole = true;

    return;
  }

  rb_str_modify_expand(run->log, run->used * 8);
  run->at = (int64_t *)RSTRING_PTR(run->log);
  run->size *= 2;
}

/* A method can go from one string to another and back, many times. */
static bool rb2c_old_notes(struct rb2c_run *run, VALUE s)
{
  long i;

  for (i = 0; i < RARRAY_LEN(run->strings); i += 3) {
    if (RARRAY_AREF(run->strings, i) != s) continue;

    run->now = s;
    run->log = RARRAY_AREF(run->strings, i + 1);
    run->whole = RTEST(RARRAY_AREF(run->strings, i + 2));
    run->place = i;
    run->at = (int64_t *)RSTRING_PTR(run->log);
    run->used = RSTRING_LEN(run->log) / 8;
    run->size = (long)rb_str_capacity(run->log) / 8;

    return true;
  }

  return false;
}

static void rb2c_new_notes(struct rb2c_run *run, VALUE s)
{
  if (!run->strings) run->strings = rb_ary_new();
  else if (!run->whole) rb_str_set_len(run->log, run->used * 8);

  if (rb2c_old_notes(run, s)) return;

  run->place = RARRAY_LEN(run->strings);
  run->log = rb_str_buf_new(64 * 8);
  run->at = (int64_t *)RSTRING_PTR(run->log);
  run->size = 64;
  run->used = 0;
  run->whole = false;
  run->now = s;

  rb_ary_push(run->strings, s);
  rb_ary_push(run->strings, run->log);
  rb_ary_push(run->strings, Qfalse);
}

static inline void rb2c_note(struct rb2c_run *run, VALUE s, int64_t i)
{
  if (RB_UNLIKELY(run->now != s)) rb2c_new_notes(run, s);

  if (run->whole) return;

  if (RB_UNLIKELY(run->used == run->size)) {
    rb2c_more_notes(run, s);

    if (run->whole) return;
  }

  run->at[run->used++] = (i << 8) | (uint8_t)RSTRING_PTR(s)[i];
}

/* From the last change to the first one. */
static void rb2c_undo(struct rb2c_run *run)
{
  long i;

  if (!run->whole) rb_str_set_len(run->log, run->used * 8);

  for (i = RARRAY_LEN(run->strings) - 3; i >= 0; i -= 3) {
    VALUE s = RARRAY_AREF(run->strings, i), log = RARRAY_AREF(run->strings, i + 1);
    long size = RSTRING_LEN(s);

    if (RB_OBJ_FROZEN(s)) continue;

    rb_str_modify(s);

    if (RTEST(RARRAY_AREF(run->strings, i + 2))) {
      memcpy(RSTRING_PTR(s), RSTRING_PTR(log), RSTRING_LEN(log) < size ? RSTRING_LEN(log) : size);
    }
    else rb2c_put_back(RSTRING_PTR(s), size, (int64_t *)RSTRING_PTR(log), RSTRING_LEN(log) / 8);
  }
}

/* `ready` is the last string that nobody shares, so that one look is enough for many bytes. */
static inline bool rb2c_set(struct rb2c_run *run, VALUE *ready, VALUE s, int64_t i, int64_t value, bool own)
{
  long size = RSTRING_LEN(s);

  if (i < 0) i += size;

  if (i < 0 || i >= size) return false;

  if (*ready != s) {
    if (RB_OBJ_FROZEN(s)) return false;

    rb_str_modify(s);
    *ready = s;
  }

  if (!own) rb2c_note(run, s, i);

  RSTRING_PTR(s)[i] = (char)value;

  return true;
}

/* In a string that is not binary, a number over 127 is a character and not a byte. */
static inline bool rb2c_push(VALUE s, int64_t value)
{
  char byte = (char)value;
  int most = rb_enc_get_index(s) == rb_ascii8bit_encindex() ? 255 : 127;

  if (value < 0 || value > most || !rb_enc_asciicompat(rb_enc_get(s))) return false;

  rb_str_cat(s, &byte, 1);

  return true;
}

static bool rb2c_append(VALUE s, VALUE other)
{
  if (!rb_enc_compatible(s, other)) return false;

  rb_str_append(s, other);

  return true;
}

static bool rb2c_plus(VALUE a, VALUE b, VALUE *out)
{
  if (!rb_enc_compatible(a, b)) return false;

  *out = rb_str_plus(a, b);

  return true;
}

static bool rb2c_times(VALUE s, int64_t count, VALUE *out)
{
  if (count < 0 || count > INT32_MAX || RSTRING_LEN(s) > INT32_MAX) return false;

  *out = rb_str_times(s, LL2NUM(count));

  return true;
}

/* A copy takes the instance variables too, so Ruby makes that one. */
static bool rb2c_dup(VALUE s, VALUE *out)
{
  if (rb_ivar_count(s) > 0) return false;

  *out = rb_str_dup(s);

  return true;
}

static bool rb2c_char(VALUE s, int64_t i, VALUE *out)
{
  long size = rb_str_strlen(s);

  if (i < -size || i >= size) return false;

  *out = rb_str_substr(s, i, 1);

  return true;
}

static bool rb2c_slice(VALUE s, int64_t i, int64_t count, VALUE *out)
{
  long size = RSTRING_LEN(s);

  if (i < 0) i += size;

  if (i < 0 || i > size || count < 0) return false;

  *out = rb_str_subseq(s, i, count < size - i ? count : size - i);

  return true;
}

static bool rb2c_reverse(VALUE s, VALUE *out)
{
  long i, size = RSTRING_LEN(s);
  int encoding = rb_enc_get_index(s);
  char *to;

  if (encoding != rb_ascii8bit_encindex() && !rb_enc_str_asciionly_p(s)) return false;

  *out = rb_str_new(0, size);
  to = RSTRING_PTR(*out);

  for (i = 0; i < size; i++) to[size - 1 - i] = RSTRING_PTR(s)[i];

  rb_enc_associate_index(*out, encoding);

  return true;
}

static VALUE rb2c_bytes(VALUE s)
{
  long i;
  VALUE list = rb_ary_new_capa(RSTRING_LEN(s));

  for (i = 0; i < RSTRING_LEN(s); i++) rb_ary_push(list, INT2FIX((uint8_t)RSTRING_PTR(s)[i]));

  return list;
}

static inline int rb2c_width(char format)
{
  return format == 'C' || format == 'c' ? 1 : format == 'n' || format == 'v' ? 2 : 4;
}

static bool rb2c_pack(VALUE list, char format, int zero, VALUE *out)
{
  long i, count = RARRAY_LEN(list);
  int k, width = rb2c_width(format);
  bool big = format == 'n' || format == 'N';
  VALUE text = rb_str_new(0, zero + count * width);
  char *to = RSTRING_PTR(text);

  if (zero) *to++ = 0;

  for (i = 0; i < count; i++) {
    VALUE item = RARRAY_AREF(list, i);

    if (!FIXNUM_P(item)) return false;

    for (k = 0; k < width; k++) *to++ = (char)(FIX2LONG(item) >> (8 * (big ? width - 1 - k : k)));
  }

  *out = text;

  return true;
}

static VALUE rb2c_unpack(VALUE s, char format)
{
  int k, width = rb2c_width(format);
  bool big = format == 'n' || format == 'N';
  long i, count = RSTRING_LEN(s) / width;
  VALUE list = rb_ary_new_capa(count);

  for (i = 0; i < count; i++) {
    const uint8_t *from = (const uint8_t *)RSTRING_PTR(s) + i * width;
    int64_t value = 0;

    for (k = 0; k < width; k++) value |= (int64_t)from[k] << (8 * (big ? width - 1 - k : k));

    rb_ary_push(list, LL2NUM(value));
  }

  return list;
}

static VALUE rb2c_ruby(VALUE self, int index, int argc, const VALUE *argv);

/* What a line inside of a method gets when the rest of the method has to run in Ruby. */
static VALUE rb2c_stay;

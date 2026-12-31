#include <math.h>
#include <ruby.h>
#include <ruby/version.h>
#include <ruby/encoding.h>
#include <ruby/ractor.h>
#include <ruby/thread.h>
#include <stdbool.h>
#include <string.h>

#define RB2C_EXACT (INT64_C(1) << 53)

struct rb2c_sum { double f, c; };

/* Integer#/ and Integer#%: they go down, and those of C go to zero. Most numbers have the same sign, and with a branch
 * for the others the next turn of a loop does not wait for the correction. */
static inline int64_t rb2c_div(int64_t a, int64_t b)
{
  int64_t q = a / b;

  return (RB_UNLIKELY((a < 0) != (b < 0)) && a % b != 0) ? q - 1 : q;
}

static inline int64_t rb2c_mod(int64_t a, int64_t b)
{
  int64_t r = a % b;

  return (RB_UNLIKELY((r < 0) != (b < 0)) && r != 0) ? r + b : r;
}

static inline int64_t rb2c_isqrt(int64_t n)
{
  int64_t r = (int64_t)sqrt((double)n);

  while (r * r > n) r--;

  while ((r + 1) * (r + 1) <= n) r++;

  return r;
}

static inline bool rb2c_pow(int64_t a, int64_t b, int64_t *out)
{
  int64_t result = 1;

  if (b < 0) return false;

  while (b > 0) {
    if ((b & 1) && __builtin_mul_overflow(result, a, &result)) return false;

    b >>= 1;

    if (b > 0 && __builtin_mul_overflow(a, a, &a)) return false;
  }

  *out = result;

  return true;
}

/* As fix_pow of CRuby, which looks at 0 and 1 before it looks for NaN. */
static inline double rb2c_int_pow(double x, double y)
{
  if (x == 1.0 || y == 0.0) return 1.0;

  if (x == 0.0) return y < 0 ? INFINITY : 0.0;

  return pow(x, y);
}

static inline double rb2c_fmod(double x, double y)
{
  double mod;

  if (isnan(y)) return y;

  mod = (isinf(y) && !isinf(x)) ? x : fmod(x, y);

  return y * mod < 0 ? mod + y : mod;
}

/* As flo_round of CRuby, for 1 to 14 digits. */
static inline double rb2c_round(double x, int digits)
{
  int exp;
  double s, f;

  if (x == 0.0 || !isfinite(x)) return x;

  frexp(x, &exp);

  if (digits >= 17 - (exp > 0 ? exp / 4 : exp / 3 - 1)) return x;

  if (digits < -(exp > 0 ? exp / 3 + 1 : exp / 4)) return 0.0;

  s = pow(10, digits);
  f = round(x * s);

  if (x > 0 && (f + 0.5) / s <= x) f += 1;

  if (x < 0 && (f - 0.5) / s >= x) f -= 1;

  return f / s;
}

/* As the sum of CRuby: Kahan-Babuska. */
static inline void rb2c_add(struct rb2c_sum *s, double x)
{
  double t;

  if (isnan(s->f)) return;

  if (isnan(x)) {
    s->f = x;
    return;
  }

  if (isinf(x)) {
    s->f = (isinf(s->f) && signbit(x) != signbit(s->f)) ? NAN : x;
    return;
  }

  if (isinf(s->f)) return;

  t = s->f + x;

  if (fabs(s->f) >= fabs(x)) s->c += (s->f - t) + x;
  else s->c += (x - t) + s->f;

  s->f = t;
}

/* The first item says which C to run. The others are checked one by one. */
static inline bool rb2c_list(VALUE v, bool ints)
{
  if (!RB_TYPE_P(v, T_ARRAY) || RBASIC_CLASS(v) != rb_cArray || RARRAY_LEN(v) == 0) return false;

  return ints ? FIXNUM_P(RARRAY_AREF(v, 0)) : RB_FLOAT_TYPE_P(RARRAY_AREF(v, 0));
}

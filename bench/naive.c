#include <ruby.h>
#define CALL(a, op, b) rb_funcall(a, op, 1, b)
static ID plus, minus, times, less, le, mod, zero;
static VALUE f(double d) { return DBL2NUM(d); }

static VALUE prime(VALUE self, VALUE number)
{
  VALUE divisor = INT2FIX(2);
  if (RTEST(CALL(number, less, INT2FIX(2)))) return Qfalse;
  while (RTEST(CALL(CALL(divisor, times, divisor), le, number))) {
    if (RTEST(rb_funcall(CALL(number, mod, divisor), zero, 0))) return Qfalse;
    divisor = CALL(divisor, plus, INT2FIX(1));
  }
  return Qtrue;
}

static VALUE steps(VALUE self, VALUE cr, VALUE ci)
{
  VALUE zr = f(0.0), zi = f(0.0), count = INT2FIX(0);
  while (RTEST(CALL(count, less, INT2FIX(100))) && RTEST(CALL(CALL(CALL(zr, times, zr), plus, CALL(zi, times, zi)), le, f(4.0)))) {
    VALUE a = CALL(CALL(CALL(zr, times, zr), minus, CALL(zi, times, zi)), plus, cr);
    zi = CALL(CALL(CALL(f(2.0), times, zr), times, zi), plus, ci);
    zr = a;
    count = CALL(count, plus, INT2FIX(1));
  }
  return count;
}

void Init_naive(void)
{
  VALUE work = rb_const_get(rb_cObject, rb_intern("Work"));
  plus = rb_intern("+"); minus = rb_intern("-"); times = rb_intern("*"); less = rb_intern("<"); le = rb_intern("<="); mod = rb_intern("%"); zero = rb_intern("zero?");
  rb_define_singleton_method(work, "prime", prime, 1);
  rb_define_singleton_method(work, "steps", steps, 2);
}

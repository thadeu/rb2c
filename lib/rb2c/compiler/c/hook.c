/* Runs the Ruby method that the C took the place of. At the end of the stack it raises the error of Ruby: if Ruby finds
 * the end by itself in the middle of this call, no `rescue` can stop that error. */
static VALUE rb2c_ruby(VALUE self, int index, int argc, const VALUE *argv)
{
  if (RB_UNLIKELY(ruby_stack_check())) rb_raise(rb_eSysStackError, "stack level too deep");

  return rb_funcallv(self, methods[index].id, argc, argv);
}

static const char *visibility(VALUE klass, VALUE name)
{
  if (RTEST(rb_funcall(klass, rb_intern("private_method_defined?"), 1, name))) return "private";

  if (RTEST(rb_funcall(klass, rb_intern("protected_method_defined?"), 1, name))) return "protected";

  return "public";
}

/* The class where the `def` put the method, or nil when it is not clear, as in an instance_eval. */
static VALUE owner_class(VALUE owner, bool singleton)
{
  if (singleton) return rb_singleton_class(owner);

  if (RB_TYPE_P(owner, T_CLASS) || RB_TYPE_P(owner, T_MODULE)) return owner;

  return owner == rb_eval_string("TOPLEVEL_BINDING.receiver") ? rb_cObject : Qnil;
}

/* A file that loads again can bring new constants. */
static void forget_constants(void)
{
  int i;

  for (i = 0; constants[i].path; i++) constants[i].value = 0;
}

/* RB2C.keep(def x ... end): the C is a line inside of the method. */
static VALUE rb2c_keep(VALUE self, VALUE name)
{
  forget_constants();

  return name;
}

/* RB2C.hook(self, index, def x ... end) runs right after the `def`. It keeps the Ruby method under another name, and puts
 * the C there. */
static VALUE rb2c_hook(VALUE self, VALUE owner, VALUE index, VALUE defined)
{
  struct rb2c_method *method = &methods[NUM2INT(index)];
  VALUE klass = owner_class(owner, method->singleton);
  VALUE name = ID2SYM(rb_intern(method->name));
  const char *seen;

  if (NIL_P(klass)) return defined;

  seen = visibility(klass, name);
  method->id = rb_intern(method->original);
  rb_define_alias(klass, method->original, method->name);

  /* The mark counts only while it is on: without it, a call from another Ractor is an error */
  rb_ext_ractor_safe(true);
  rb_define_method(klass, method->name, method->code, method->argc);

  /* After `module_function`, the module has its own copy of the method */
  if (method->both) {
    rb_define_alias(rb_singleton_class(klass), method->original, method->name);
    rb_define_singleton_method(klass, method->name, method->code, method->argc);
  }

  rb_ext_ractor_safe(false);

  forget_constants();
  rb_funcall(klass, rb_intern(seen), 1, name);

  return name;
}

void Init_rb2c_app(void)
{
  VALUE module = rb_define_module("RB2C");
  int i;

  for (i = 0; constants[i].path; i++) rb_gc_register_address(&constants[i].value);

  rb2c_check_lists();
  rb2c_main = rb_ractor_local_storage_value_newkey();
  rb_ractor_local_storage_value_set(rb2c_main, Qtrue);

  rb2c_stay = rb_obj_freeze(rb_obj_alloc(rb_cObject));
  rb_define_const(module, "STAY", rb2c_stay);

  rb_define_singleton_method(module, "hook", rb2c_hook, 3);
  rb_define_singleton_method(module, "keep", rb2c_keep, 1);

  rb_ext_ractor_safe(true);

  for (i = 0; methods[i].name; i++) {
    if (!methods[i].original) rb_define_singleton_method(module, methods[i].name, methods[i].code, methods[i].argc);
  }

  rb_ext_ractor_safe(false);
}

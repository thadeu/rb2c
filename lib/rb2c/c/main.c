#include <ruby.h>

#define OPTIONS 5

struct rb2c_file { const char *path; const unsigned char *data; long size; };
extern const struct rb2c_file rb2c_files[];
void Init_rb2c_app(void);

/* RB2C.code(path): the bytecode of a file inside the binary, or nil. */
static VALUE file_code(VALUE self, VALUE path)
{
  const struct rb2c_file *file;

  for (file = rb2c_files; file->path; file++) {
    if (strcmp(file->path, StringValueCStr(path)) == 0) return rb_str_new((const char *)file->data, file->size);
  }

  return Qnil;
}

/* The C extensions ask for files too: the linker sends their rb_require here. */
VALUE __wrap_rb_require(const char *name)
{
  return rb_funcall(rb_cObject, rb_intern("require"), 1, rb_str_new_cstr(name));
}

int main(int argc, char **argv)
{
  int i;
  char **list = calloc(argc + OPTIONS + 1, sizeof(char *));

  ruby_sysinit(&argc, &argv);

  {
    RUBY_INIT_STACK;
    ruby_init();
    rb_define_module_function(rb_define_module("RB2C"), "code", file_code, 1);
    Init_rb2c_app();

    list[0] = argv[0];
    list[1] = "--disable=gems,did_you_mean,error_highlight,syntax_suggest,rubyopt";
    list[2] = "-W:no-experimental";
    list[3] = "-e";
    list[4] = "RubyVM::InstructionSequence.load_from_binary(RB2C.code('boot')).eval";
    list[5] = "--";

    for (i = 1; i < argc; i++) list[OPTIONS + i] = argv[i];

    return ruby_run_node(ruby_options(argc + OPTIONS, list));
  }
}

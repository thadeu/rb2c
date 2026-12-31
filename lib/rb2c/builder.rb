# frozen_string_literal: true

require 'fileutils'
require 'rb2c/outside'
require 'rb2c/unit'

module RB2C
  # Turns an app into a binary, or into an extension for the Ruby that is running.
  class Builder
    include Outside

    # Without -fno-thread-jumps, gcc 14.2 gives a wrong answer for a < b and a <= b when one is NaN. Without
    # -fno-optimize-sibling-calls, a recursion that never ends does not fill the stack, and never stops.
    FLAGS = ['-O2', '-ffp-contract=off', '-fno-math-errno', '-fno-thread-jumps', '-fno-optimize-sibling-calls', '-w',
             '-ffunction-sections', '-fdata-sections',].freeze

    # What `make runtime` builds: `src` is the source of CRuby after make, and `ruby` is where it was installed.
    RUNTIME = ENV.fetch('RB2C_RUNTIME', '/opt/rb2c')

    attr_reader :times, :unit

    def initialize(main, folder)
      @main = File.expand_path(main)
      @root = File.dirname(@main)
      @folder = folder
      @times = {}

      raise Error, "there is no file #{main}" unless File.file?(@main)
      raise Error, 'build and ext need Linux: use `make build`' unless RUBY_PLATFORM.include?('linux')

      FileUtils.mkdir_p(folder)
    end

    # An app.rb that loads a .so: `ruby folder/main.rb`.
    def extension
      compile_ruby([@main, *relatives(@main)])

      step('gcc') do
        gcc('-fPIC', '-shared', *headers, "#{@folder}/app.c", '-o', "#{@folder}/rb2c_app.so", '-s', '-lm')
      end

      @unit.program.files.each_key { |path| copy(path) }
    end

    # One file with the app, its libraries and CRuby.
    def binary(output)
      raise Error, "--static needs the Ruby of `make runtime`, in #{RUNTIME}" unless File.directory?("#{RUNTIME}/src")

      own = [@main, *relatives(@main)]
      libraries = nil

      step('find libraries') { libraries = library_files(own) }
      compile_ruby([*own, *libraries.keys])
      step('bytecode') { embed(own, libraries) }
      step('gcc') { link(output) }
      step('strip') { run('strip', output) }
    end

    private

    def gcc(*) = run(ENV.fetch('CC', 'gcc'), *FLAGS, *)

    # Of the Ruby in the PATH, which is the one that will load the extension.
    def headers
      script = 'puts RbConfig::CONFIG.values_at(%q(rubyhdrdir), %q(rubyarchhdrdir))'

      run('ruby', '-rrbconfig', '-e', script).lines(chomp: true).map { "-I#{it}" }
    end

    def compile_ruby(paths)
      step('ruby to C') do
        @unit = Unit.new(paths)

        File.write("#{@folder}/app.c", @unit.c_code)
      end
    end

    # A file of the app, as it is seen from the main one.
    def inside(path) = path == @main ? 'main.rb' : path.delete_prefix("#{@root}/")

    def copy(path)
      code = @unit.ruby_code(path)
      code = code.sub(/\A(?:#.*\n)*/) { "#{it}require_relative 'rb2c_app';" } if path == @main

      target = "#{@folder}/#{inside(path)}"
      FileUtils.mkdir_p(File.dirname(target))
      File.binwrite(target, code)
    end

    def relatives(path, seen = [])
      File.read(path).scan(/^\s*require_relative ['"]([^'"]+)['"]/).flatten.each do |name|
        file = "#{File.expand_path(name.delete_suffix('.rb'), File.dirname(path))}.rb"
        next if seen.include?(file)
        raise Error, "#{file} is outside the folder of the app" unless file.start_with?("#{@root}/")

        seen << file
        relatives(file, seen)
      end

      seen
    end

    # Loads each `require 'x'` of the app once, to see which files it brings.
    def library_files(own)
      names = own.flat_map { File.read(it).scan(/^\s*require ['"]([^'"]+)['"]/) }.flatten.uniq
      script = 'old = $LOADED_FEATURES.dup; ARGV.each { require it }; puts $LOADED_FEATURES - old, "--", $LOAD_PATH'
      output = run(ruby, '--disable=gems', '-W0', *include_flags, '-e', script, *names)
      features, paths = output.split("--\n").map { it.lines(chomp: true) }

      features.select { it.end_with?('.rb') }.to_h do |file|
        root = paths.select { file.start_with?("#{it}/") }.max_by(&:size)

        [file, "/rb2c/lib/#{file.delete_prefix("#{root}/")}"]
      end
    end

    def ruby = "#{RUNTIME}/ruby/bin/ruby"

    # RB2C_LIB=folder:folder has the libraries that are not in the standard library.
    def include_flags = ENV.fetch('RB2C_LIB', '').split(':').map { "-I#{it}" }

    def embed(own, libraries)
      files = own.to_h { |path| [path, "/rb2c/app/#{inside(path)}"] }.merge(libraries)
      sources = files.map { |path, name| [name, @unit.ruby_code(path)] }
      sources << ['boot', File.read("#{__dir__}/boot.rb")]

      sources.each_with_index { |(_, code), index| File.binwrite("#{@folder}/#{index}.rb", code) }
      File.write("#{@folder}/names", sources.map(&:first).join("\n"))
      run(ruby, '--disable=gems', "#{__dir__}/bytecode.rb", @folder)

      File.write("#{@folder}/files.c", files_c(sources.map(&:first)))
    end

    # The bytes go in with .incbin, which costs gcc nothing.
    def files_c(names)
      data = names.each_index.map do |index|
        <<~TEXT
          __asm__(".section .rodata\\n.balign 16\\nrb2c_f#{index}:\\n.incbin \\"#{@folder}/#{index}.bin\\"\\n.previous\\n");
          extern const unsigned char rb2c_f#{index}[];
        TEXT
      end
      rows = names.each_with_index.map do |name, index|
        %(  {"#{name}", rb2c_f#{index}, #{File.size("#{@folder}/#{index}.bin")}},\n)
      end

      "struct rb2c_file { const char *path; const unsigned char *data; long size; };\n\n" \
        "#{data.join}\nconst struct rb2c_file rb2c_files[] = {\n#{rows.join}  {0}\n};\n"
    end

    def link(output)
      source = "#{RUNTIME}/src"
      parts = Dir["#{source}/ext/**/*.a", "#{source}/enc/*.a"]
      includes = ["#{source}/include", *Dir["#{source}/.ext/include/*-linux*"]].map { "-I#{it}" }

      gcc(*includes, "#{__dir__}/c/main.c", "#{@folder}/app.c", "#{@folder}/files.c", "#{source}/ext/extinit.o",
          "#{source}/enc/encinit.o", *parts, "#{source}/libruby-static.a", '-Wl,--gc-sections', '-Wl,--wrap=rb_require',
          '-Wl,-Bstatic', '-lz', '-lgmp', '-lcrypt', '-Wl,-Bdynamic', '-lm', '-lpthread', '-ldl', '-o', output)
    end
  end
end

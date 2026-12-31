# frozen_string_literal: true

module RB2C
  # The variables of a file such as .env. It is also inside a pack, where it runs before Bundler, so it has no
  # `require`.
  module EnvFile
    LINE = /\G\s*(?:\#.*
            |(?:export\s+)?(?<name>[A-Za-z_]\w*)[ \t]*=[ \t]*
             (?:'(?<raw>[^']*)'|"(?<text>(?:\\.|[^"\\])*)"|(?<plain>(?!["'\#])(?:(?![ \t]\#).)*?))(?:[ \t]+\#.*)?
            |)[ \t]*(?:\n|\z)/x

    SIGNS = { 'n' => "\n", 't' => "\t", 'r' => "\r" }.freeze

    class Wrong < StandardError
    end

    def self.read(path)
      text = File.read(path, encoding: 'UTF-8').delete_prefix("\uFEFF").gsub("\r\n", "\n")
      list = {}
      place = 0

      while place < text.size
        found = LINE.match(text, place) or raise Wrong, "#{path}:#{line(text, place)}: write it as KEY=value"
        list[found[:name]] = value(found, list) if found[:name]
        place = found.end(0)
      end

      list
    end

    # The place is before the empty lines that come first.
    def self.line(text, place) = text[0, text.index(/\S/, place) || place].count("\n") + 1

    # 'text' stays as it is. In the others, ${NAME} is a variable from above, or of the machine.
    def self.value(found, list)
      return found[:raw] if found[:raw]

      text = found[:text]&.gsub(/\\(.)/m) { SIGNS.fetch(it[1], it[1]) } || found[:plain]

      text.gsub(/\$\{(\w+)\}/) { list.fetch(Regexp.last_match(1)) { ENV.fetch(Regexp.last_match(1), '') } }
    end

    # What the machine has comes first. usual: the values that a pack gives, which are weaker than the file.
    def self.load(path, usual = {})
      read(path).each { |name, value| ENV[name] = value if !ENV.key?(name) || ENV[name] == usual[name] }
    end
  end
end

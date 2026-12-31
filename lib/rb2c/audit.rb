# frozen_string_literal: true

require 'json'
require 'rb2c/archive'
require 'rb2c/contents'
require 'rb2c/outside'
require 'rb2c/secrets'

module RB2C
  # Says what is wrong with an app before `rb2c build`. It only reads. `fix` only writes `.rb2cignore`.
  class Audit
    include Outside

    # line: what `.rb2cignore` needs. Without it, only the developer can fix it. A tip is not a problem.
    Finding = Data.define(:path, :why, :line, :tip) do
      def self.fix(path, why, line = "/#{path}") = new(path:, why:, line:, tip: false)
      def self.stop(path, why) = new(path:, why:, line: nil, tip: false)
      def self.tip(path, why) = new(path:, why:, line: nil, tip: true)
    end

    # What only a developer needs, at the top of the app.
    WEIGHT = ['.git', '.github', '.bundle', '.ruby-lsp', '.vscode', '.idea', 'node_modules', 'test', 'spec', 'coverage',
              'vendor/bundle',].freeze
    LARGE = 10_000_000

    def initialize(app, command: nil, keep: [])
      @app = File.expand_path(app)
      raise Error, "there is no folder #{app}" unless File.directory?(@app)

      @web = File.file?("#{@app}/config.ru")
      @command = command
      @keep = [*(@web ? Packer::WEB[:keep] : []), *keep]
    end

    def findings
      @contents = Contents.new(@app, keep: @keep)

      [*files, *lines, *start, *ruby]
    end

    # Adds the lines to the end, where they win over the ones before.
    def fix(findings)
      new = findings.filter_map(&:line).uniq
      return new if new.empty?

      path = "#{@app}/#{Contents::FILE}"
      old = File.file?(path) ? File.read(path) : "# What stays out of the pack. The rules are those of a .gitignore.\n"
      old += "\n" unless old.empty? || old.end_with?("\n")

      File.write(path, "#{old}#{new.join("\n")}\n")

      new
    end

    private

    def files
      found = {}
      sizes = Hash.new(0)

      @contents.each do |path, stat|
        top = found.keys.find { path.start_with?("#{it}/") }
        sizes[top] += stat.size if stat.file?
        next if top

        finding = look(path, stat)
        found[path] = finding if finding
      end

      found.map { |path, one| sizes[path] < 100_000 ? one : one.with(why: "#{one.why} (#{megabytes(sizes[path])})") }
    end

    def look(path, stat)
      return folder(path) if stat.directory?
      return unless stat.file?
      return Finding.fix(path, 'a secret, and who has the pack can read it') if Secrets.secret?(@app, path)
      return Finding.fix(path, 'a file of macOS', '.DS_Store') if File.basename(path) == '.DS_Store'
      return if own?(path)
      return Finding.fix(path, 'a pack that rb2c made') if Archive.pack?("#{@app}/#{path}")

      Finding.tip(path, "a large file: #{megabytes(stat.size)}") if stat.size > LARGE
    end

    def folder(path)
      return Finding.fix(path, 'the app does not need it to run', "/#{path}/") if WEIGHT.include?(path)

      return if own?(path.delete_suffix('.data')) || !path.end_with?('.data') || !data?("#{@app}/#{path}")

      Finding.fix(path, 'the data of a pack', "/#{path}/")
    end

    # What `rb2c build` makes here has the name of the folder, and never goes into itself.
    def own?(path) = path == File.basename(@app) && (!File.file?("#{@app}/#{path}") || Archive.pack?("#{@app}/#{path}"))

    def data?(folder) = Dir["#{folder}/versions/*/keep"].any?

    def megabytes(size) = format('%.1f MB', size / 1e6)

    # A line for something that git does not keep either is normal: it is not there in a clean copy.
    def lines
      git = Ignore.of("#{@app}/.gitignore")

      (@contents.ignore.rules - @contents.ignore.used.keys).filter_map do |rule|
        path = rule.pattern.delete_prefix('**/')
        next if WEIGHT.include?(path) || Secrets.named?(File.basename(path)) || git.hidden?(path, folder: true)

        Finding.tip(Contents::FILE, "nothing is like `#{rule.line}`")
      end
    end

    def start
      name = (@command || Packer::RAILS).first
      return [] if !(@command || @web) || there?(name)
      return [Finding.stop(name, 'the command is not in this app')] if @command

      [Finding.stop(name, 'there is no such file, so say what to run with --command')]
    end

    # Without the gems, the command can be of one of them.
    def there?(name)
      return true if ["#{@app}/#{name}", "#{@app}/bin/#{name}"].any? { File.file?(it) }

      !@command.nil? && @web && (survey.nil? || survey[:gems].any? { it[:commands].include?(name) })
    end

    def ruby
      return [] if survey
      return [Finding.tip('Gemfile', "not checked: #{@old}")] if @old

      [Finding.stop('Gemfile', "the gems are not ready: #{@broken}")]
    end

    def survey
      return @survey if @survey || @broken || @old

      @survey = look_at(@app)
    rescue OldRuby => e
      @old = e.message
      nil
    rescue Error => e
      # The first line is the command, and the next one is what Ruby said
      first, second = e.message.lines(chomp: true)
      @broken = short((second || first).sub(/\A\S+:\d+:in .+?': /, ''))
      nil
    end

    # Before `bundle install`, Bundler names every gem of the app.
    def short(text)
      names = text[/\ACould not find (.+) in locally installed gems/, 1]&.split(', ')
      return text unless names

      more = " and #{names.size - 2} more" if names.size > 2

      "#{names.first(2).join(', ')}#{more} not found. Run `bundle install`"
    end
  end
end

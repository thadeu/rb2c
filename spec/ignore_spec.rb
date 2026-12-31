# frozen_string_literal: true

require 'fileutils'

RSpec.describe RB2C::Packer::Ignore do
  names = ['docs', 'lib', 'a.log', 'b.rb', '.env', 'x y']
  patterns = ['docs', 'docs/', '/docs', 'lib/docs', '*.log', '/*.log', '**/b.rb', 'lib/**', 'lib/**/a.log', '!a.log',
              '!docs/', '?.rb', '[ab].*', '.*', 'x y', 'x\\ y', '# docs', '', '   ', '*.log  ', '!lib/docs/a.log',
              'docs/*', '**/docs', '\\!docs', '*',].freeze

  def git(*) = Open3.capture2e({ 'GIT_CONFIG_GLOBAL' => '/dev/null' }, 'git', *)

  # git is the one that knows the rules.
  it 'leaves out the same files as a .gitignore, for hundreds of lists of lines' do
    random = Random.new(5)

    Dir.mktmpdir do |app|
      git('init', '-q', app)
      folders = ['', 'docs', 'lib', 'lib/docs', 'docs/lib/docs']
      folders.product(names.drop(2)).each do |folder, name|
        FileUtils.mkdir_p("#{app}/#{folder}")
        File.write("#{app}/#{folder}/#{name}", '')
      end

      400.times do
        lines = patterns.sample(random.rand(1..5), random:)
        ['.gitignore', '.rb2cignore'].each { File.write("#{app}/#{it}", "#{lines.join("\n")}\n") }

        expected = git('-C', app, 'ls-files', '-oz', '--exclude-standard').first.split("\0").sort
        found = RB2C::Packer::Contents.new(app).each.select { |_, stat| stat.file? }.map(&:first)
        expect(found.reject { it.start_with?('.git/') }.sort).to eq(expected), lines.inspect
      end
    end
  end

  it 'knows the lines that did nothing' do
    ignore = described_class.new(['docs', 'dcos', '# text'])
    ignore.hidden?('docs', folder: true)

    expect((ignore.rules - ignore.used.keys).map(&:line)).to eq(['dcos'])
  end
end

# frozen_string_literal: true

RSpec.describe 'rb2c' do
  def rb2c(*) = ruby(Helpers::EXE, *)

  it 'explains an option that check does not have' do
    expect(rb2c('check', '--why').first).to eq("rb2c: check has no option --why. It has --all\n")
  end

  it 'prints the C' do
    output, = rb2c('c', "#{Helpers::FIXTURES}/hello/lib/numbers.rb")

    expect(output).to include('/* Numbers.squares (int) -> int */')
  end

  it 'takes the folder where it runs, and its name' do
    Dir.mktmpdir do |folder|
      FileUtils.mkdir_p("#{folder}/shop/exe")
      File.write("#{folder}/shop/exe/tool", "puts 'it works'")

      runs = [['audit'], ['build'], ['build', '.'], ['build', '-o', 'other']].map do |args|
        Bundler.with_unbundled_env do
          Open3.capture2e(RbConfig.ruby, Helpers::EXE, *args, '--command', 'exe/tool', chdir: "#{folder}/shop")
        end
      end

      expect(runs.map { |_, status| status.exitstatus }).to eq([0, 0, 0, 0])
      expect(runs.map { |output, _| output[%r{^(\w+): \w+/\w+, [\d.]+ MB}, 1] }).to eq([nil, 'shop', 'shop', 'other'])
      expect(Open3.capture2e({ 'HOME' => folder }, "#{folder}/shop/shop").first).to eq("it works\n")
    end
  end

  # What `rb2c build` says in a folder with these files.
  def build(*names)
    Dir.mktmpdir do |folder|
      FileUtils.mkdir_p("#{folder}/shop/lib")
      ['lib/other.rb', *names].each { File.write("#{folder}/shop/#{it}", "puts '#{it}'") }

      output, status = Bundler.with_unbundled_env do
        Open3.capture2e(RbConfig.ruby, Helpers::EXE, 'build', '-v', chdir: "#{folder}/shop")
      end
      return output unless status.success?

      "#{output[/runs: .*/]} -> #{Open3.capture2e({ 'HOME' => folder }, "#{folder}/shop/shop").first}"
    end
  end

  it 'finds the script of a folder' do
    expect(build('hello.rb')).to eq("runs: hello.rb -> hello.rb\n")
    expect(build('app.rb', 'hello.rb')).to eq("runs: app.rb -> app.rb\n")
    expect(build('app.rb', 'main.rb')).to eq("runs: main.rb -> main.rb\n")
  end

  it 'says what to do when it cannot know what to run' do
    expect(build('one.rb', 'two.rb')).to eq("rb2c: which one? rb2c build one.rb, or rb2c build two.rb\n")
    expect(build).to start_with('rb2c: there is no app here')
    expect(build('config.ru')).to include('say what it runs', 'command: puma', 'volumes: [storage')
  end

  describe 'the words of Go' do
    around do |example|
      Dir.mktmpdir do |folder|
        @folder = File.realpath(folder)
        File.write("#{@folder}/main.rb", "puts ARGV.inspect\nexit 3")
        example.run
      end
    end

    def go(*, env: {})
      Bundler.with_unbundled_env do
        Open3.capture2e({ 'HOME' => "#{@folder}/home" }.merge(env), RbConfig.ruby, Helpers::EXE, *, chdir: @folder)
      end
    end

    it 'runs a script with its arguments and its exit code, and leaves nothing' do
      output, status = go('run', 'main.rb', '-v', 'one')

      expect([output, status.exitstatus]).to eq([%(["-v", "one"]\n), 3])
      expect(Dir.children(@folder)).to eq(['main.rb'])
    end

    it 'runs the methods of a script in C, also the ones of its first file' do
      File.write("#{@folder}/main.rb", <<~RUBY)
        def total(n) = n.times.sum { |i| i * i }

        p total(10), method(:total).source_location, __FILE__ == $0, __dir__, DATA.read
        __END__
        data
      RUBY

      expect(go('run', 'main.rb').first).to eq("285\nnil\ntrue\n#{@folder.inspect}\n\"data\\n\"\n")
    end

    # An app that has its command in bin/, and one with an option that Go has too.
    it 'runs a command of an app, and gives it all its arguments' do
      Dir.mkdir("#{@folder}/bin")
      File.write("#{@folder}/config.ru", '')
      File.write("#{@folder}/bin/rails", 'p [Dir.pwd, *ARGV]')
      File.write("#{@folder}/bin/hello", "#!/bin/sh\necho hello $1")
      File.chmod(0o755, "#{@folder}/bin/hello")

      expect(go('run').first).to include('say what it runs')
      File.write("#{@folder}/.rb2c", "command: bin/rails server\n")

      expect(go('run').first).to eq("#{[@folder, 'server'].inspect}\n")
      expect(go('run', '--command', 'bin/rails test').first).to eq("#{[@folder, 'test'].inspect}\n")
      expect(go('run', '.', 'rails', 'server', '-p', '1').first).to eq("#{[@folder, 'server', '-p', '1'].inspect}\n")
      expect(go('run', '.', 'hello', 'you').first).to eq("hello you\n")
    end

    it 'builds an app with what its .rb2c says, and keeps its volumes in the next version' do
      { 'config.ru' => '', '.rb2c' => "command: bin/count\nvolumes: [storage]\n", 'storage/mine' => '',
        'bin/count' => "File.write('storage/runs', 'x', mode: 'a')\np Dir['storage/*'], File.size('storage/runs')", }
        .each do |path, text|
          FileUtils.mkdir_p(File.dirname("#{@folder}/#{path}"))
          File.write("#{@folder}/#{path}", text)
        end

      Dir.mkdir("#{@folder}/log")
      File.write("#{@folder}/.rb2cignore", '')

      runs = Array.new(2) do |version|
        File.write("#{@folder}/version", version)
        expect(go('build', '-o', 'shop').first.lines.drop(1).join).to eq(<<~TEXT)
          \s inside, and not needed to run: log
          \s `rb2c audit --fix` leaves them out
        TEXT

        Open3.capture2e({ 'HOME' => @folder }, "#{@folder}/shop", chdir: @folder).first
      end

      expect(runs).to eq([1, 2].map { "[\"storage/runs\"]\n#{it}\n" })
    end

    it 'gives run the variables of a file, and never puts them in the file of build' do
      File.write("#{@folder}/main.rb", 'p ENV.values_at("ONE", "TWO"), ARGV')
      File.write("#{@folder}/.env", "ONE=1\nTWO=2\n")

      expect(go('run', '--env', '.env', 'main.rb', '--env', 'x', env: { 'TWO' => 'mine' }).first)
        .to eq(%(["1", "mine"]\n["--env", "x"]\n))
      expect(go('build', '--env', '.env').first)
        .to eq("rb2c: --env .env is for the file that you make: ./NAME --env .env\n")
    end

    it 'says at once that run makes no file' do
      File.write("#{@folder}/config.ru", '')

      expect(go('run', '-o', 'x').first).to eq("rb2c: run makes no file. For one: rb2c build -o NAME\n")
      expect(go('run', '.', '-o', 'x').first).to start_with('rb2c: -o is not a command')
    end

    it 'puts the file where -o says, and goes to the folder of -C' do
      Dir.mkdir("#{@folder}/bin")
      built = [['-o', 'bin/', 'main.rb'], ['-o', 'out/shop', '-ldflags=-s -w', 'main.rb']].map { go('build', *it).last }
      inside = go('build', '-C', @folder, '-o', 'here').last

      expect([*built, inside]).to all(be_success)
      expect(['bin/main', 'out/shop', 'here'].map { File.executable?("#{@folder}/#{it}") }).to all(be(true))
    end

    it 'prints one line, and the rest only with -v or RB2CFLAGS' do
      here = RB2C::Target.here

      expect(go('build').first).to match(/\A\S+: #{here}, [\d.]+ MB, 0 methods in C, in [\d.]+ s\n\z/)
      expect(go('build', '-v').first).to include('survey', 'gzip', 'inside: main.rb')
      expect(go('build', env: { 'RB2CFLAGS' => '-v' }).first).to include('survey')
      expect(go('build', '-x').first).to include('survey.rb')
    end

    it 'has the variables and the targets' do
      env = { 'RB2COS' => 'linux', 'RB2CARCH' => 'amd64' }

      expect(go('env', 'RB2COS', 'RB2CARCH', env:).first).to eq("linux\namd64\n")
      expect(go('env').first).to include("RB2COS='#{RB2C::Target.here.os}'", "RB2CVERSION='#{RB2C::VERSION}'")
      expect(go('tool', 'dist', 'list').first.split).to include(RB2C::Target.here.to_s, 'linux/amd64')
      expect(go('version').first).to eq("rb2c version #{RB2C::VERSION} #{RB2C::Target.here}\n")
    end

    it 'says what it cannot build, before it does anything' do
      other = RB2C::Target.here.arch == 'arm64' ? 'amd64' : 'arm64'
      wrong = { { 'RB2COS' => 'windows' } => /no target windows/,
                { 'RB2COS' => 'darwin', 'RB2CARCH' => other } => /needs a Mac with/, }

      wrong.each { |env, why| expect(go('build', env:).first).to match(why) }
      expect(go('build', '-race').first).to start_with('rb2c: -race is of Go')
      expect(go('build', '-ldflags=-X main.version=1').first).to start_with('rb2c: -ldflags is of Go')
    end
  end

  it 'knows the command that the person wanted, and shows its help' do
    expect(rb2c('bild').first).to eq("rb2c: there is no command `bild`. Is it `build`?\n")
    expect(rb2c('build', '--help').first).to eq(RB2C::Help::COMMANDS['build'])
    expect(rb2c('help', 'check').first).to eq(RB2C::Help::COMMANDS['check'])
  end

  it 'says that --docker needs Docker' do
    Dir.mktmpdir do |folder|
      File.write("#{folder}/main.rb", 'puts 1')
      command = [RbConfig.ruby, Helpers::EXE, 'build', '--docker']
      output, = Open3.capture2e({ 'PATH' => '/nothing' }, *command, chdir: folder)

      expect(output).to match(%r{\Arb2c: linux/\w+ needs Docker here, and it does not run\n\z})
    end
  end

  describe '--platform' do
    around do |example|
      Dir.mktmpdir do |folder|
        @folder = File.realpath(folder)
        File.write("#{@folder}/main.rb", 'puts 1')
        example.run
      end
    end

    let(:here) { RB2C::Target.here }

    # Without Docker, unless the block gives another PATH.
    def platform(*, path: ENV.fetch('PATH'))
      Bundler.with_unbundled_env do
        Open3.capture2e({ 'PATH' => path }, RbConfig.ruby, Helpers::EXE, 'build', *, chdir: @folder)
      end
    end

    # A Docker that writes what it got, and a file as rb2c does.
    def docker
      Dir.mkdir("#{@folder}/bin")
      File.write("#{@folder}/bin/docker", <<~SH)
        #!/bin/sh
        [ "$1" = info ] && exit 0
        printf '%s\\n' "$(echo "$@" | tr '\\n' ' ')" >> #{@folder}/calls
        for last; do :; done
        case "$last" in *amd64) [ -f #{@folder}/bad ] && { echo 'rb2c: no gcc' >&2; exit 1; } ;; esac
        echo "$last: $5, 1.0 MB"
      SH
      File.chmod(0o755, "#{@folder}/bin/docker")

      "#{@folder}/bin:#{ENV.fetch('PATH')}"
    end

    it 'makes a file for each system, with its name' do
      output, status = platform('-o', 'dist/shop', '--platform', 'linux/amd64,linux/arm64', '--docker', '--trim',
                                path: docker)

      expect(output).to eq("dist/shop-linux-amd64: linux/amd64, 1.0 MB\ndist/shop-linux-arm64: linux/arm64, 1.0 MB\n")
      expect(status).to be_success
      expect(File.readlines("#{@folder}/calls").sort.map { it[/rb2c build.*|--trim.*/].strip })
        .to all(match(%r{--trim -o dist/shop-linux-\w+\z}))
      expect(File.read("#{@folder}/calls")).not_to match(/--platform \S+,|--docker/)
    end

    it 'makes the one of this machine without Docker, also from a name' do
      output, status = platform('.', 'shop', "--platform=#{here}")

      expect(status).to be_success
      expect(output).to start_with("shop-#{here.os}-#{here.arch}: #{here}, ")
      expect(Open3.capture2e({ 'HOME' => @folder }, "#{@folder}/shop-#{here.os}-#{here.arch}").first).to eq("1\n")
    end

    it 'says what `all` cannot make here' do
      output, status = platform('--platform', 'all', '--docker', path: docker)

      expect(status).to be_success
      expect(output.scan(/^not made: (\S+)/).flatten).to eq(['darwin/amd64', 'darwin/arm64'])
      expect(output).to include('darwin/amd64 needs a Mac with Intel')
    end

    it 'finishes the others when one fails, and ends with an error' do
      File.write("#{@folder}/bad", '')
      output, status = platform('-o', 'shop', '--platform', 'all', '--docker', path: docker)

      expect(output).to include('shop-linux-arm64: linux/arm64')
      expect(output).to end_with("rb2c: linux/amd64: the build in Docker failed:\nno gcc\n")
      expect(status.exitstatus).to eq(1)
    end

    it 'stops before the first build when a name is wrong' do
      path = docker
      answers = [['linux'], ['linux/arm64,darwin/riscv'], []].map { platform('--platform', *it, path:).first }

      expect(answers).to match([/no target linux\./, %r{no target darwin/riscv\.}, /--platform needs `all`/])
      expect(File.exist?("#{@folder}/calls")).to be(false)
    end
  end

  it 'explains a wrong command, a missing file and a missing argument' do
    answers = [['fly'], ['check', 'nothing.rb'], ['c'], ['ext']].map { |args| rb2c(*args) }

    expect(answers.map { |_, status| status.exitstatus }).to all(eq(1))
    expect(answers.map(&:first)).to all(match(/\Arb2c: /))
  end
end

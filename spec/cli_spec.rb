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
      FileUtils.mkdir_p("#{folder}/shop")
      File.write("#{folder}/shop/main.rb", "puts 'it works'")

      runs = [['audit'], ['build'], ['build', '.'], ['build', '-o', 'other']].map do |args|
        Bundler.with_unbundled_env do
          Open3.capture2e(RbConfig.ruby, Helpers::EXE, *args, chdir: "#{folder}/shop")
        end
      end

      expect(runs.map { |_, status| status.exitstatus }).to eq([0, 0, 0, 0])
      expect(runs.map { |output, _| output[%r{^(\w+): \w+/\w+, [\d.]+ MB}, 1] }).to eq([nil, 'shop', 'shop', 'other'])
      expect(Open3.capture2e({ 'HOME' => folder }, "#{folder}/shop/shop").first).to eq("it works\n")
    end
  end

  describe 'the words of Go' do
    around do |example|
      Dir.mktmpdir do |folder|
        @folder = File.realpath(folder)
        File.write("#{@folder}/main.rb", "puts ARGV.inspect\nexit 3")
        example.run
      end
    end

    def write(files)
      files.each do |path, text|
        FileUtils.mkdir_p(File.dirname("#{@folder}/#{path}"))
        File.write("#{@folder}/#{path}", text)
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

    it 'runs a command of an app without a main.rb, and gives it all its arguments' do
      File.delete("#{@folder}/main.rb")
      write('Gemfile' => '', 'bin/rails' => 'p [Dir.pwd, *ARGV]', 'bin/hello' => "#!/bin/sh\necho hello $1")
      File.chmod(0o755, "#{@folder}/bin/hello")

      expect(go('run').first).to eq("rb2c: there is no main.rb here, so say what to run: rb2c run . bin/server\n")
      expect(go('run', '.', 'bin/rails', 'server', '-p', '1').first)
        .to eq("#{[@folder, 'server', '-p', '1'].inspect}\n")
      expect(go('run', '.', 'hello', 'you').first).to eq("hello you\n")
    end

    it 'builds a file of any folder, and takes the app of the Gemfile above it' do
      write('Gemfile' => '', 'apps/api/cmd/main.rb' => "require_relative '../../../lib/name'\nputs NAME, ARGV",
            'apps/api/cmd/other.rb' => 'puts 2', 'lib/name.rb' => 'NAME = :api', '.rb2cignore' => '')
      runs = ['apps/api/cmd/main.rb', 'apps/api/cmd', 'apps/api/cmd/other.rb'].map do |path|
        expect(go('build', '-v', '-o', 'api', path).first).to include("inside: all of #{@folder}, because it has a Gem")

        Open3.capture2e({ 'HOME' => @folder }, "#{@folder}/api", 'x').first
      end

      expect(runs).to eq(["api\nx\n", "api\nx\n", "2\n"])
      expect(go('run', 'apps/api/cmd/main.rb', 'y').first).to eq("api\ny\n")
    end

    it 'says which file to pass, when a folder has nothing that starts' do
      File.rename("#{@folder}/main.rb", "#{@folder}/shop.rb")

      expect(go('build').first)
        .to eq("rb2c: there is no main.rb here, and no Gemfile. Pass a file, as in: rb2c build shop.rb\n")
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
      expect(go('run', '-o', 'x').first).to eq("rb2c: run makes no file. For one: rb2c build -o NAME\n")

      File.delete("#{@folder}/main.rb")
      write('Gemfile' => '')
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
      here = RB2C::Machine::Target.here

      expect(go('build').first).to match(/\A\S+: #{here}, [\d.]+ MB, 0 methods in C, in [\d.]+ s\n\z/)
      expect(go('build', '-v').first).to include('survey', 'gzip', 'inside: main.rb')
      expect(go('build', env: { 'RB2CFLAGS' => '-v' }).first).to include('survey')
      expect(go('build', '-x').first).to include('survey.rb')
    end

    it 'has the variables and the targets' do
      env = { 'RB2COS' => 'linux', 'RB2CARCH' => 'amd64' }

      expect(go('env', 'RB2COS', 'RB2CARCH', env:).first).to eq("linux\namd64\n")
      expect(go('env').first).to include("RB2COS='#{RB2C::Machine::Target.here.os}'", "RB2CVERSION='#{RB2C::VERSION}'")
      expect(go('tool', 'dist', 'list').first.split)
        .to include(RB2C::Machine::Target.here.to_s, 'darwin/amd64', 'darwin/arm64', 'linux/amd64')
      expect(go('version').first).to eq("rb2c version #{RB2C::VERSION} #{RB2C::Machine::Target.here}\n")
    end

    it 'says the commit, in a file of rb2c' do
      Dir.mktmpdir do |folder|
        FileUtils.cp_r(['exe', 'lib'].map { File.expand_path("../#{it}", __dir__) }, folder)
        File.write("#{folder}/lib/rb2c/commit", "1a2b3c4\n")

        # Bundler has the version of this repository already, from the gemspec
        output, = Open3.capture2e({ 'RUBYOPT' => '' }, RbConfig.ruby, "#{folder}/exe/rb2c", 'version')

        expect(output).to eq("rb2c version #{RB2C::VERSION} (1a2b3c4) #{RB2C::Machine::Target.here}\n")
      end
    end

    it 'says what it cannot build, before it does anything' do
      mac = { 'RB2COS' => 'darwin', 'RB2CARCH' => 'arm64' }
      wrong = { { 'RB2COS' => 'windows' } => /no target windows/,
                mac.merge('RB2CARCH' => '386') => %r{no target darwin/386}, }

      wrong.each { |env, why| expect(go('build', env:).first).to match(why) }
      expect(go('build', '--docker', env: mac).first).to include('darwin/arm64 needs a Mac with Apple Silicon')
      expect(go('build', '--docker', env: mac.merge('RB2CARCH' => 'amd64')).first)
        .to include('darwin/amd64 needs a Mac with Intel')
      expect(go('build', '-race').first).to start_with('rb2c: -race is of Go')
      expect(go('build', '-ldflags=-X main.version=1').first).to start_with('rb2c: -ldflags is of Go')
    end
  end

  it 'knows the command that the person wanted, and shows its help' do
    expect(rb2c('bild').first).to eq("rb2c: there is no command `bild`. Is it `build`?\n")
    expect(rb2c('build', '--help').first).to eq(RB2C::TUI::Help::COMMANDS['build'])
    expect(rb2c('help', 'check').first).to eq(RB2C::TUI::Help::COMMANDS['check'])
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

    let(:here) { RB2C::Machine::Target.here }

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
      expect(output).to include('darwin/amd64 needs a Mac with Intel', 'darwin/arm64 needs a Mac with Apple Silicon')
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

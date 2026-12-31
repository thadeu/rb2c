# frozen_string_literal: true

require 'puma'
require 'puma/configuration'
require 'puma/launcher'
require 'ract'
require_relative 'option'

# MODE=go: each calculation runs in a Ractor. WORKERS=4: four processes, as people run Puma today.
class Web
  include Ract::Async

  HEADERS = { 'content-type' => 'text/plain' }.freeze
  YEARS = 100

  def initialize(mode) = @mode = mode

  def call(env)
    body = env['PATH_INFO'] == '/price' ? price : 'ok'

    [200, HEADERS.dup, [body]]
  end

  private

  def price
    total = @mode == 'go' ? go { Option.paths(1, YEARS) }.value : Option.paths(1, YEARS)

    format('%.12f', total / YEARS)
  end
end

settings = Puma::Configuration.new do |config|
  config.bind 'tcp://0.0.0.0:3000'
  config.threads 4, Integer(ENV.fetch('THREADS', 4))
  config.workers Integer(ENV.fetch('WORKERS', 0))
  config.log_requests false
  config.app Web.new(ENV.fetch('MODE', 'plain'))
end

Puma::Launcher.new(settings).run

# frozen_string_literal: true

require 'kino'
require_relative 'option'

# The same answers as web.rb, on a server whose workers are Ractors that stay open: 4 of them, in one process.
APP = Ractor.shareable_proc do |env|
  body = env['PATH_INFO'] == '/price' ? format('%.12f', Option.paths(1, 100) / 100) : 'ok'

  [200, { 'content-type' => 'text/plain' }, [body]]
end

Kino::Server.run(APP, bind: '0.0.0.0', port: 3000, workers: 4, threads: 1, mode: :ractor, lanes: ENV.key?('LANES'))

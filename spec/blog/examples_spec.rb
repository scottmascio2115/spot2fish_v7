# frozen_string_literal: true

require 'rails_helper'
require 'open3'
require 'socket'
require 'timeout'

# The Ruby in a blog post is there to be copied, so it has to work. Every
# ```ruby block in content/blog runs here: one with RSpec examples in it is
# loaded as part of this suite, and any other is a script, run on its own by
# the example below that is named after its post.
module BlogExamples
  Block = Struct.new(:slug, :code) do
    def spec? = code.include?('RSpec.describe')

    def file
      @file ||= Tempfile.create(["#{slug}-", '.rb']).tap { |f| f.write(code) && f.close }.path
    end
  end

  ALL = BlogPost.all.flat_map do |post|
    post.body.scan(/^```ruby\n(.*?)^```/m).flatten.map { |code| Block.new(post.slug, code) }
  end
  SCRIPTS = ALL.reject(&:spec?).index_by(&:slug)

  ALL.select(&:spec?).each { |block| load block.file }
end

RSpec.describe 'Ruby examples in the blog posts' do
  after(:all) { BlogExamples::ALL.each { |block| FileUtils.rm_f(block.file) } }

  def script(slug) = BlogExamples::SCRIPTS.fetch(slug).file

  # A web server that answers every request with `status`.
  def with_server(status)
    server = TCPServer.new('127.0.0.1', 0)
    thread = Thread.new { loop { answer(server.accept, status) } }
    yield "http://127.0.0.1:#{server.addr[1]}/"
  ensure
    thread&.kill
    server&.close
  end

  def answer(socket, status)
    socket.readpartial(10_000)
    socket.write("HTTP/1.1 #{status} Test\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
    socket.close
  end

  def run_load_test(status)
    with_server(status) do |url|
      Open3.capture2(RbConfig.ruby, script('tdd-everything-heroku-load-testing'), url, '1').first
    end
  end

  it 'has a check for every script' do
    expect(BlogExamples::SCRIPTS.keys)
      .to contain_exactly('tdd-everything-heroku-load-testing', 'tdd-everything-azure-load-testing')
  end

  it 'reports how fast a server answers and how many pages failed (Part 2)' do
    healthy = run_load_test(200)
    broken = run_load_test(500)

    expect(healthy).to match(/\A95 of 100 pages came back within \d+ ms\n0 failed\n\z/)
    expect(broken).to include('10 failed')
  end

  it 'has a timeout that starts over with each piece of an answer, as Part 4 says' do
    server = TCPServer.new('127.0.0.1', 0)
    trickle = Thread.new do
      socket = server.accept
      socket.readpartial(10_000)
      socket.write("HTTP/1.1 200 OK\r\nContent-Length: 5\r\nConnection: close\r\n\r\n")
      5.times { sleep(0.7) && socket.write('x') } # sleep-ok: the slow answer is what is being tested
      socket.close
    end
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    response = HTTParty.get("http://127.0.0.1:#{server.addr[1]}/", timeout: 1)

    expect(response.body).to eq('xxxxx')
    expect(Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).to be >= 3.4
  ensure
    trickle&.kill
    server&.close
  end

  it 'answers late, the way a slow service does (Part 4)' do
    port = TCPServer.open('127.0.0.1', 0) { |server| server.addr[1] }
    pid = spawn(RbConfig.ruby, script('tdd-everything-azure-load-testing'), port.to_s, '1')
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    response = Timeout.timeout(20) do
      Net::HTTP.post(URI("http://127.0.0.1:#{port}/"), '{}')
    rescue Errno::ECONNREFUSED
      sleep 0.1 # sleep-ok: the interval of a poll, bounded by the timeout above, while the script starts
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      retry # retry-ok: the script isn't listening yet; the timeout above bounds it
    end

    expect(response.code).to eq('200')
    expect(Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).to be >= 0.9
  ensure
    Process.kill('TERM', pid)
    Process.wait(pid)
  end
end

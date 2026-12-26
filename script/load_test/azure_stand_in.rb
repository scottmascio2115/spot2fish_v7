# frozen_string_literal: true

require 'json'
require 'socket'

module LoadTest
  # Plays Azure OpenAI on this machine: answers every chat request with `status`
  # after `seconds`. The load test never reaches the real one, which would cost
  # money and measure Microsoft's servers instead of ours.
  class AzureStandIn
    attr_reader :port, :calls

    def initialize(seconds: 0, status: 200)
      @seconds = seconds
      @status = status
      @calls = 0
      @server = TCPServer.new('127.0.0.1', 0)
      @port = @server.addr[1]
      @thread = Thread.new { loop { Thread.new(@server.accept) { |socket| answer(socket) } } }
    end

    def env = { 'azure_url' => "http://127.0.0.1:#{port}/chat", 'azure_api_key' => 'load-test' }

    def stop
      @thread.kill
      @server.close
    end

    private

    def answer(socket)
      length = 0
      while (line = socket.gets) && line != "\r\n"
        length = line.split(':').last.to_i if line.match?(/\Acontent-length:/i)
      end
      socket.read(length)
      @calls += 1
      sleep @seconds
      body = JSON.generate(choices: [{ message: { role: 'assistant', content: 'Try a chartreuse spinnerbait.' } }])
      socket.write("HTTP/1.1 #{@status} Stand-in\r\nContent-Type: application/json\r\nRetry-After: 10\r\n" \
                   "Content-Length: #{body.bytesize}\r\nConnection: close\r\n\r\n#{body}")
    rescue SystemCallError, IOError
      nil # the app hung up first, which is what its timeout is for
    ensure
      socket.close
    end
  end
end

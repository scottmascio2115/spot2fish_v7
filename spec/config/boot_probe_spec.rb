# frozen_string_literal: true

require 'rails_helper'

# The contract of spec/support/boot_probe.rb, which S2F-121, S2F-122 and
# S2F-124 reuse unchanged. No example here boots the app: the child process is
# stubbed, except where the wrapped script runs in plain Ruby.
RSpec.describe BootProbe do
  def status(success)
    instance_double(Process::Status, success?: success, to_s: success ? 'pid 1 exit 0' : 'pid 1 exit 1')
  end

  describe '.child_env' do
    it 'unsets RAILS_ENV, RACK_ENV and every unset: name, then sets RAILS_ENV and lets env: win' do
      child = described_class.child_env(
        rails_env: :production, env: { APP_HOST: 'mail.example.test' },
        unset: %i[APP_HOST LOG_FORMAT], test_database_url: false
      )

      expect(child).to eq(
        'RAILS_ENV' => 'production', 'RACK_ENV' => nil,
        'APP_HOST' => 'mail.example.test', 'LOG_FORMAT' => nil
      )
      expect(child).to have_key('RACK_ENV').and have_key('LOG_FORMAT')
    end

    it 'leaves DATABASE_URL inherited unless test_database_url: true' do
      child = described_class.child_env(rails_env: 'test', env: {}, unset: [], test_database_url: false)

      expect(child).not_to have_key('DATABASE_URL')
    end

    it 'points DATABASE_URL at the suite\'s own test database when asked' do
      child = described_class.child_env(rails_env: 'production', env: {}, unset: [], test_database_url: true)
      url = URI.parse(child.fetch('DATABASE_URL'))

      expect(url.scheme).to eq('postgres')
      expect(url.path).to eq("/#{ActiveRecord::Base.connection_db_config.database}")
    end

    it 'lets env: override the test DATABASE_URL' do
      child = described_class.child_env(rails_env: 'production', env: { 'DATABASE_URL' => 'postgres://override/db' },
                                        unset: [], test_database_url: true)

      expect(child['DATABASE_URL']).to eq('postgres://override/db')
    end
  end

  describe '.read' do
    it 'runs bin/rails runner from Rails.root as an argument array, with the child env' do
      allow(Open3).to receive(:capture2e).and_return(["PROBE_JSON:{\"ok\":true}\n", status(true)])

      result = described_class.read(rails_env: 'production', script: '{ "ok" => true }',
                                    env: { 'APP_HOST' => 'mail.example.test' }, unset: %w[APP_HOST])

      expect(result).to eq('ok' => true)
      expect(Open3).to have_received(:capture2e).with(
        hash_including('RAILS_ENV' => 'production', 'RACK_ENV' => nil, 'APP_HOST' => 'mail.example.test'),
        RbConfig.ruby, 'bin/rails', 'runner', a_string_including('{ "ok" => true }'),
        chdir: Rails.root.to_s
      )
    end

    it 'parses the last PROBE_JSON line, not the last line, ignoring log lines around it' do
      output = <<~OUT
        {"level":"info","msg":"booting"}
        PROBE_JSON:{"value":"stale"}
        PROBE_JSON:{"value":"final"}
        {"level":"info","msg":"shutting down"}
      OUT
      allow(Open3).to receive(:capture2e).and_return([output, status(true)])

      expect(described_class.read(rails_env: 'production', script: '{}')).to eq('value' => 'final')
    end

    it 'ignores a PROBE_JSON marker that does not start the line' do
      output = "log: PROBE_JSON:{\"value\":\"quoted\"}\nPROBE_JSON:{\"value\":\"real\"}\nlog: PROBE_JSON:{}\n"
      allow(Open3).to receive(:capture2e).and_return([output, status(true)])

      expect(described_class.read(rails_env: 'production', script: '{}')).to eq('value' => 'real')
    end

    it 'read_with_output returns the result and the full output; read returns the result only' do
      output = "[boot] SOME_VAR is not a valid whole number; using 3\nPROBE_JSON:{\"ok\":true}\n"
      allow(Open3).to receive(:capture2e).and_return([output, status(true)])

      expect(described_class.read_with_output(rails_env: 'test', script: '{}')).to eq([{ 'ok' => true }, output])
      expect(described_class.read(rails_env: 'test', script: '{}')).to eq('ok' => true)
    end

    it 'raises Failed with the exit status and the full output when the boot fails' do
      allow(Open3).to receive(:capture2e).and_return(["PROBE_JSON:{}\nRuntimeError: boom\n", status(false)])

      expect { described_class.read(rails_env: 'production', script: '{}') }
        .to raise_error(BootProbe::Failed, /production boot failed \(pid 1 exit 1\).*RuntimeError: boom/m)
    end

    it 'raises Failed with the output when the boot succeeds without a PROBE_JSON line' do
      allow(Open3).to receive(:capture2e).and_return(["just logs\n", status(true)])

      expect { described_class.read(rails_env: 'test', script: '{}') }
        .to raise_error(BootProbe::Failed, /test boot printed no PROBE_JSON: line.*just logs/m)
    end

    it 'never puts the environment it passes into the failure message' do
      allow(Open3).to receive(:capture2e).and_return(["boom\n", status(false)])

      env = { 'SMTP_PASSWORD' => 'probe-dummy-77' }

      expect { described_class.read(rails_env: 'production', script: '{}', env:) }
        .to raise_error(BootProbe::Failed) { |error| expect(error.message).not_to include('probe-dummy-77') }
    end
  end

  describe '.wrap' do
    it 'makes the script print its last expression as exactly one PROBE_JSON line' do
      script = "puts 'noise'\nvalue = 41 + 1\n{ 'answer' => value, 'list' => [1, nil, 'x'] }"
      output, process = Open3.capture2e(RbConfig.ruby, '-e', described_class.wrap(script))

      expect(process).to be_success
      expect(output.lines.grep(/\APROBE_JSON:/)).to eq(["PROBE_JSON:{\"answer\":42,\"list\":[1,null,\"x\"]}\n"])
    end
  end
end

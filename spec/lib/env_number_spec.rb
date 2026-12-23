# frozen_string_literal: true

require 'rails_helper'

# EnvNumber parses a numeric environment variable read at boot. It is handed
# the raw string (it never reads the environment itself) and returns either the
# number or the default; anything it cannot use is reported as one stderr line
# that names the variable and the default, never the value.
RSpec.describe EnvNumber do
  describe '.integer' do
    def integer(raw)
      described_class.integer(raw, name: 'JOB_THREADS', default: 3, min: 1)
    end

    let(:warning) { "[boot] JOB_THREADS is not a valid whole number; using 3\n" }

    it 'integer: blank uses the default quietly' do
      [nil, '', '   ', "\t\n"].each do |raw|
        result = nil
        expect { result = integer(raw) }.not_to output.to_stderr
        expect(result).to eq(3), "#{raw.inspect} did not give the default"
      end
    end

    it 'integer: accepts a whole number' do
      { '30' => 30, ' 30 ' => 30, '1' => 1, '010' => 10, '+4' => 4 }.each do |raw, expected|
        result = nil
        expect { result = integer(raw) }.not_to output.to_stderr
        expect(result).to eq(expected), "#{raw.inspect} gave #{result.inspect}"
      end
    end

    it 'integer: falls back to the default with a warning for anything else' do
      %w[abc 15s 1.5 0x10 1e3 0 -2 0b11].each do |raw|
        result = nil
        expect { result = integer(raw) }.to output(warning).to_stderr
        expect(result).to eq(3), "#{raw.inspect} gave #{result.inspect}"
      end
    end

    it 'integer: the warning names the variable and the default but never the raw value' do
      raw = 'secret-looking-7731'
      expect { integer(raw) }.to output(/\A\[boot\] JOB_THREADS .*; using 3\n\z/).to_stderr
      expect { integer(raw) }.not_to output(/secret-looking|7731/).to_stderr
    end

    it 'integer: min is inclusive, so 0 is honoured when the minimum is 0' do
      result = nil
      expect do
        result = described_class.integer('0', name: 'SOLID_QUEUE_SHUTDOWN_TIMEOUT', default: 15, min: 0)
      end.not_to output.to_stderr
      expect(result).to eq(0)

      expect { result = described_class.integer('-1', name: 'SOLID_QUEUE_SHUTDOWN_TIMEOUT', default: 15, min: 0) }
        .to output("[boot] SOLID_QUEUE_SHUTDOWN_TIMEOUT is not a valid whole number; using 15\n").to_stderr
      expect(result).to eq(15)
    end
  end

  describe '.float' do
    def rate(raw)
      described_class.float(raw, name: 'SENTRY_TRACES_SAMPLE_RATE', default: 0.1, range: 0.0..1.0)
    end

    let(:warning) { "[boot] SENTRY_TRACES_SAMPLE_RATE is not a valid number in 0.0..1.0; using 0.1\n" }

    it 'float: blank uses the default quietly' do
      [nil, '', '  '].each do |raw|
        result = nil
        expect { result = rate(raw) }.not_to output.to_stderr
        expect(result).to eq(0.1), "#{raw.inspect} did not give the default"
      end
    end

    it 'float: accepts a number in range' do
      { '0.25' => 0.25, '1' => 1.0, '0' => 0.0, ' 0.5 ' => 0.5, '1.0' => 1.0, '0.0' => 0.0 }.each do |raw, expected|
        result = nil
        expect { result = rate(raw) }.not_to output.to_stderr
        expect(result).to eq(expected), "#{raw.inspect} gave #{result.inspect}"
        expect(result).to be_a(Float)
      end
    end

    it 'float: falls back on a non-number or an out-of-range number, with a warning' do
      %w[abc 10% NaN Infinity -Infinity 10 -1 1.0001 -0.0001].each do |raw|
        result = nil
        expect { result = rate(raw) }.to output(warning).to_stderr
        expect(result).to eq(0.1), "#{raw.inspect} gave #{result.inspect} (nothing is clamped)"
      end
    end

    it 'float: a number too large for a Float (Infinity) falls back like any other' do
      result = nil
      expect { result = rate('1e400') }.to output(/^#{Regexp.escape(warning)}/).to_stderr
      expect(result).to eq(0.1)
    end

    it 'float: the warning never contains the raw value' do
      expect { rate('7.31415') }.not_to output(/7\.31415/).to_stderr
    end
  end
end

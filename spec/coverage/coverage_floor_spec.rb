# frozen_string_literal: true

require 'rails_helper'
require 'open3'
require_relative 'floor'

# The coverage floor only protects anything while its own wiring holds: the
# numbers are sane, every critical file it names still exists (a renamed file
# would otherwise lose its floor without anyone noticing), a normal RSpec run
# does not apply it, and the CI summary can be produced from a report.
RSpec.describe CoverageFloor do
  it 'sets a whole-app minimum for both line and branch coverage' do
    expect(described_class::OVERALL.keys).to contain_exactly(:line, :branch)
    expect(described_class::OVERALL.values).to all(be_between(50, 100))
  end

  it 'names only critical files that exist' do
    missing = described_class::CRITICAL_FILES.keys.reject { |path| Rails.root.join(path).file? }

    expect(missing).to be_empty, "spec/coverage/floor.rb lists files that are gone: #{missing.join(', ')}"
  end

  it 'gives every critical file a line minimum, and only known criteria' do
    described_class::CRITICAL_FILES.each do |path, minimums|
      expect(minimums.keys - %i[line branch]).to be_empty, "unknown criterion for #{path}"
      expect(minimums[:line]).to be_between(90, 100), "line minimum for #{path}"
    end
  end

  it 'is not applied to an ordinary RSpec run (only bin/coverage-collate applies it)' do
    expect(SimpleCov.minimum_coverage).to be_empty
    expect(SimpleCov.minimum_coverage_by_file_overrides).to be_empty
  end

  it 'records branch coverage as well as line coverage' do
    expect(SimpleCov.coverage_criteria).to include(:line, :branch)
  end

  describe '.apply' do
    let(:recorder) do
      Class.new do
        attr_reader :calls

        def initialize
          @calls = []
          @criterion = nil
        end

        def coverage(criterion, &)
          @criterion = criterion
          instance_eval(&)
        end

        def minimum(percent, per: nil)
          @calls << [@criterion, percent, per]
        end
      end.new
    end

    it 'sets the whole-app minimums and one minimum per critical file and criterion' do
      described_class.apply(recorder)

      expect(recorder.calls).to include([:line, described_class::OVERALL[:line], nil],
                                        [:branch, described_class::OVERALL[:branch], nil])
      per_file = recorder.calls.select(&:last)
      expect(per_file.size).to eq(described_class::CRITICAL_FILES.values.sum(&:size))
      expect(per_file).to include([:line, described_class::CRITICAL_FILES['app/models/spot.rb'][:line],
                                   'app/models/spot.rb'])
    end
  end

  describe 'bin/coverage-summary' do
    def file_entry(covered_lines:, total_lines:, covered_branches:, total_branches:)
      { 'covered_lines' => covered_lines, 'total_lines' => total_lines,
        'missed_lines' => total_lines - covered_lines,
        'covered_branches' => covered_branches, 'total_branches' => total_branches }
    end

    let(:report) do
      {
        'total' => { 'lines' => { 'covered' => 15, 'total' => 20, 'percent' => 75.0 },
                     'branches' => { 'covered' => 2, 'total' => 6, 'percent' => 33.33 } },
        'coverage' => {
          'app/models/spot.rb' => file_entry(covered_lines: 5, total_lines: 10, covered_branches: 0,
                                             total_branches: 4),
          'app/controllers/admin/x_controller.rb' => file_entry(covered_lines: 10, total_lines: 10,
                                                                covered_branches: 2, total_branches: 2)
        }
      }
    end

    it 'prints the total, a row per directory and the critical files below their floor' do
      Tempfile.create(['coverage', '.json']) do |file|
        file.write(report.to_json)
        file.flush

        output, status = Open3.capture2e(Rails.root.join('bin/coverage-summary').to_s, file.path)

        expect(status).to be_success, output
        expect(output).to include('| **Whole app** | 75.00% (15/20) | 33.33% (2/6) |')
        expect(output).to include('| app/models | 1 | 50.00% (5/10) | 0.00% (0/4) |')
        expect(output).to include('| app/controllers | 1 | 100.00% (10/10) | 100.00% (2/2) |')
        expect(output).to match(%r{\| app/models/spot.rb \| 50.00% \(5/10\) \| 0.00% \(0/4\) \| .* \| BELOW FLOOR \|})
      end
    end

    it 'fails clearly when the report is missing' do
      output, status = Open3.capture2e(Rails.root.join('bin/coverage-summary').to_s, 'tmp/no-such-report.json')

      expect(status).not_to be_success
      expect(output).to include('no such file')
    end
  end
end

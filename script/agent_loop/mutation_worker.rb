# frozen_string_literal: true

# One mutation worker process (started by script/agent_loop/mutation_runner.rb
# inside its own copy of the app, with its own database). For every job on
# stdin it writes the mutated file, forks, and runs the named specs in the fork.
# One JSON object per line in, one per line out.
#
# The mutated file must be loaded for the first time inside the fork, after it
# was rewritten. Two modes keep that true while paying the boot cost once:
#
#   cold  loads the gems only. The fork boots the whole app. Always safe.
#   warm  also boots the app and loads rails_helper, so the fork only has to run
#         the specs. Safe for a file the boot did not load (the app autoloads
#         lazily in test); the ready message lists the files it did load, and
#         the runner sends those to the cold process instead.
#
# Either way a fork refuses to run if the file is already loaded.
require 'json'

ENV['RAILS_ENV'] = 'test'
# The compile cache is keyed on a file's size and modification second: a
# same-length mutation written within that second would run the cached original.
ENV['DISABLE_BOOTSNAP_COMPILE_CACHE'] = '1'

root = Dir.pwd
mode, *subject_files = ARGV
protocol = $stdout.dup
$stdout.reopen($stderr)

require File.join(root, 'config/application')
require 'rspec/core'
if mode == 'warm'
  $LOAD_PATH.unshift(File.join(root, 'spec'))
  require 'spec_helper'
  require 'rails_helper'
end

# Runs one job in a fork and reports whether the specs passed.
class MutationJob
  def initialize(root, job)
    @root = root
    @job = job
    @path = File.join(root, job.fetch('file'))
    @log = File.join(root, 'tmp', 'mutation-run.log')
  end

  def call
    original = File.read(@path)
    File.write(@path, @job['source']) if @job['source']
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    status = wait(fork { run_specs }, started + @job.fetch('timeout'))
    seconds = (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).round(2)
    { id: @job['id'], status:, seconds:, log: status == 'failed' && @job['source'].nil? ? tail : nil }
  ensure
    File.write(@path, original) if original
  end

  private

  def run_specs
    Process.setpgid(0, 0)
    $stdout.reopen(@log, 'w')
    $stderr.reopen($stdout)
    loaded = $LOADED_FEATURES.include?(@path)
    warn "#{@job['file']} was loaded before the fork: its mutants would never run" if loaded
    code = if loaded
             3
           else
             RSpec::Core::Runner.run(['--fail-fast', '--no-profile', '--format', 'progress',
                                      *@job.fetch('specs')])
           end
    $stdout.flush
    exit!(code.to_i.zero? ? 0 : [code.to_i, 1].max)
  rescue Exception => e # rubocop:disable Lint/RescueException -- forked child: any exception, even SystemExit, must end in exit!(1) so the parent's at_exit hooks never run here
    warn "#{e.class}: #{e.message}"
    exit!(1)
  end

  def wait(pid, deadline)
    loop do
      _, status = Process.wait2(pid, Process::WNOHANG)
      return outcome(status) if status
      return timeout(pid) if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline

      sleep 0.02
    end
  end

  def outcome(status)
    return 'preloaded' if status.exitstatus == 3

    status.success? ? 'passed' : 'failed'
  end

  def timeout(pid)
    begin
      Process.kill('KILL', -pid)
    rescue Errno::ESRCH, Errno::EPERM
      Process.kill('KILL', pid)
    end
    Process.wait(pid)
    'timeout'
  end

  def tail = File.exist?(@log) ? File.read(@log).lines.last(40).join : ''
end

loaded = subject_files.select { |file| $LOADED_FEATURES.include?(File.join(root, file)) }
protocol.puts(JSON.generate(ready: true, loaded:))
protocol.flush
$stdin.each_line do |line|
  protocol.puts(JSON.generate(MutationJob.new(root, JSON.parse(line)).call))
  protocol.flush
end
# Skip at_exit hooks: a warm process has SimpleCov started and would write a
# coverage report for a run that measured nothing.
exit!(0)

# frozen_string_literal: true

require 'rails_helper'

# Job failures through the path production uses: the Solid Queue adapter, a row
# in the queue tables, a real Solid Queue worker executing it, and sentry-rails'
# Active Job integration around `perform`.
#
# Untyped on purpose: a `type:` would include ActiveJob::TestHelper, which
# forces the :test adapter back in.
RSpec.describe 'Sentry reporting for background jobs', :sentry_capture do
  around do |example|
    original = ActiveJob::Base.queue_adapter
    ActiveJob::Base.queue_adapter = :solid_queue
    example.run
  ensure
    ActiveJob::Base.queue_adapter = original
  end

  before do
    SolidQueue::Job.destroy_all
    # A job outside ApplicationJob (as Rails' own mail, storage and broadcast
    # jobs are): nothing in the app rescues its error.
    stub_const('PlainFailingJob', Class.new(ActiveJob::Base) do # rubocop:disable Rails/ApplicationJob -- no handlers, on purpose
      def perform(_email, _note)
        raise ArgumentError, 'plain job failed'
      end
    end)
    # One of ours: ApplicationJob reports and drops it.
    stub_const('AppFailingJob', Class.new(ApplicationJob) do
      def perform(_email)
        raise KeyError, 'app job failed'
      end
    end)
  end

  def work_off
    worker = SolidQueue::Worker.new(queues: '*', threads: 1, polling_interval: 0.01)
    worker.mode = :inline
    worker.start
  end

  it 'is the adapter sentry-rails instruments itself' do
    expect(PlainFailingJob.new.already_supported_by_sentry_integration?).to be(false)
  end

  describe 'a job that raises with nothing to rescue it' do
    before do
      PlainFailingJob.perform_later('private.person@example.com', 'secret note 7781')
      work_off
    end

    let(:event) { sent(sentry_error_events.sole) }

    it 'is reported exactly once' do
      expect(sentry_error_events.size).to eq(1)
      expect(event['exception']['values'].last).to include('type' => 'ArgumentError',
                                                           'value' => a_string_including('plain job failed'))
    end

    it 'is left as a failed execution for the hourly sweep' do
      expect(SolidQueue::FailedExecution.count).to eq(1)
    end

    it 'names the job and does not send its arguments' do
      expect(JSON.generate(event)).to include('PlainFailingJob')
      expect(everything_sent).not_to include('private.person@example.com')
      expect(everything_sent).not_to include('secret note')
    end

    it 'is marked unhandled and attaches no user' do
      expect(event['exception']['values'].last['mechanism']).to include('handled' => false)
      expect(event['user']).to eq({})
    end
  end

  describe 'one of the app jobs failing' do
    before do
      AppFailingJob.perform_later('private.person@example.com')
      work_off
    end

    it 'is reported exactly once, by ApplicationJob, with the job details and no arguments' do
      event = sent(sentry_error_events.sole)

      expect(event['exception']['values'].last).to include('type' => 'KeyError')
      expect(event['extra']).to include('dropped_job' => 'AppFailingJob', 'executions' => 1)
      expect(everything_sent).not_to include('private.person@example.com')
    end

    it 'leaves nothing behind in the queue' do
      expect(SolidQueue::FailedExecution.count).to eq(0)
      expect(SolidQueue::Job.where(finished_at: nil).count).to eq(0)
    end
  end

  # A job that rescues an error and hands it to Rails.error. Rails adds the
  # job it is running, arguments and all, to the report's context.
  describe 'an error handled inside a job and reported through Rails.error' do
    before do
      stub_const('HandlingJob', Class.new(ApplicationJob) do
        def perform(email)
          Rails.error.handle(KeyError, context: { recipient: email }) { raise KeyError, 'handled in a job' }
        end
      end)
      HandlingJob.perform_later('private.person@example.com')
      work_off
    end

    let(:event) { sent(sentry_error_events.sole) }

    it 'is sent once, as handled, and the job still finishes' do
      expect(event['exception']['values'].last).to include('type' => 'KeyError',
                                                           'value' => a_string_including('handled in a job'))
      expect(event['exception']['values'].last['mechanism']).to include('handled' => true)
      expect(SolidQueue::Job.sole.finished_at).to be_present
      expect(SolidQueue::FailedExecution.count).to eq(0)
    end

    it 'names the job and sends neither its arguments nor the context value' do
      expect(event['contexts']['rails.error']).to eq('job' => 'HandlingJob', 'recipient' => '[Filtered]')
      expect(everything_sent).not_to include('private.person@example.com')
    end
  end

  describe 'what the SDK adds to a stored job' do
    it 'is trace headers only: no user, no request data' do
      Sentry.set_user(email: 'signed.in@example.com', ip_address: '203.0.113.9')
      PlainFailingJob.perform_later('x', 'y')

      stored = SolidQueue::Job.sole.arguments
      expect(stored['arguments']).to eq(%w[x y])
      expect(JSON.generate(stored)).not_to include('signed.in@example.com')
      expect(JSON.generate(stored)).not_to include('203.0.113.9')
    end
  end

  describe 'a job that succeeds' do
    it 'sends nothing with tracing off' do
      stub_const('QuietJob', Class.new(ApplicationJob) { def perform; end })

      QuietJob.perform_later
      work_off

      expect(sentry_events).to be_empty
      expect(SolidQueue::Job.sole.finished_at).to be_present
    end
  end
end

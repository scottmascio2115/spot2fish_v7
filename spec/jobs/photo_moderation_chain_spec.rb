# frozen_string_literal: true

require 'rails_helper'

# spec/jobs/moderate_photo_job_spec.rb replaces ContentModerationService with an
# instance_double and stubs both notification jobs, so the whole path from an
# upload to the email a member receives never ran in one piece. Here only the
# Azure Content Safety HTTP endpoint is faked (WebMock); the upload callback,
# ModeratePhotoJob, the real service, the notification jobs and the mailers all
# run for real. The notification jobs run on the calling thread, and the
# moderation job is run (with its retries) with exactly the arguments the
# upload callback enqueued, once the upload has finished, as the queue would in
# production.
RSpec.describe 'Photo moderation, upload to notification', :photo_moderation, type: :job do
  include WebMock::API
  include ActiveJob::TestHelper

  let(:endpoint) { 'https://content-safety.example.test' }
  let(:analyze_url) { %r{\A#{Regexp.escape(endpoint)}/contentsafety/image:analyze} }
  let(:deliveries) { ActionMailer::Base.deliveries }
  let(:enqueued_moderations) { [] }
  let(:screened_requests) { [] }

  def perform_inline(*job_classes)
    job_classes.each do |job|
      allow(job).to receive(:perform_later) { |*args| job.perform_now(*args) }
    end
  end

  def stub_content_safety(severity: 0, status: 200)
    body = { categoriesAnalysis: [{ category: 'Sexual', severity: severity },
                                  { category: 'Violence', severity: 0 }] }.to_json
    stub_request(:post, analyze_url)
      .with { |request| screened_requests << request }
      .to_return(status: status, body: body, headers: { 'Content-Type' => 'application/json' })
  end

  # A real image: the service transcodes every photo before sending it.
  def attach_image(record, name, bytes = TestImages.png)
    record.public_send(name).attach(io: StringIO.new(bytes), filename: 'x.png', content_type: 'image/png')
    record
  end

  # Content Safety as this card assumes Azure behaves: an image it can take (a
  # JPEG of at most 2048 px and under 4 MB) gets severities, anything else a
  # 400 with Azure's documented error body.
  def stub_content_safety_limits
    stub_request(:post, analyze_url).to_return do |request|
      screened_requests << request
      image = Base64.strict_decode64(JSON.parse(request.body).dig('image', 'content'))
      azure_would_accept?(image) ? content_safety_verdict : content_safety_refusal
    end
  end

  def azure_would_accept?(image)
    TestImages.jpeg?(image) && image.bytesize < 4.megabytes && TestImages.dimensions(image).max <= 2048
  end

  def content_safety_verdict
    { status: 200, body: { categoriesAnalysis: [{ category: 'Sexual', severity: 0 }] }.to_json }
  end

  def content_safety_refusal
    { status: 400, body: { error: { code: 'InvalidRequestBody', message: 'Image is not valid.' } }.to_json }
  end

  # Attaches the image, then performs whatever the upload callback enqueued,
  # followed by any retries the job schedules for itself.
  def upload_and_moderate(record, name, bytes = TestImages.png)
    attach_image(record, name, bytes)
    enqueued_moderations.shift(enqueued_moderations.size).each { |args| ModeratePhotoJob.perform_now(*args) }
    perform_enqueued_jobs(only: ModeratePhotoJob) while enqueued_jobs.any? { |job| job[:job] == ModeratePhotoJob }
    record
  end

  # `require 'webmock'` alone does not hook the HTTP adapters, so switch WebMock
  # on for these examples and restore the suite's prior state afterwards.
  around do |example|
    WebMock.enable!
    WebMock.disable_net_connect!
    example.run
  ensure
    WebMock.allow_net_connect!
    WebMock.reset!
    WebMock.disable!
  end

  before do
    allow(ENV).to receive(:fetch).and_call_original
    allow(ENV).to receive(:fetch).with('content_safety_url', nil).and_return(endpoint)
    allow(ENV).to receive(:fetch).with('content_safety_api_key', nil).and_return('test-key')
    allow(ENV).to receive(:fetch).with('content_safety_threshold', nil).and_return(nil)
    allow(Sentry).to receive(:capture_message)
    allow(Sentry).to receive(:capture_exception)
    allow(ModeratePhotoJob).to receive(:perform_later) { |*args| enqueued_moderations << args }
    perform_inline(ReportNotificationJob, AvatarModerationNotificationJob)
  end

  describe 'an unsafe avatar' do
    let(:user) { create(:user, email: 'angler@example.com') }

    it 'is screened once, queued for purge, and the member is emailed' do
      stub_content_safety(severity: 6)
      user
      deliveries.clear

      expect { upload_and_moderate(user, :avatar) }.to have_enqueued_job(ActiveStorage::PurgeJob)

      expect(screened_requests.size).to eq(1)
      expect(screened_requests.first.headers['Ocp-Apim-Subscription-Key']).to eq('test-key')
      sent = Base64.strict_decode64(JSON.parse(screened_requests.first.body).dig('image', 'content'))
      expect(TestImages.jpeg?(sent)).to be(true)
      expect(deliveries.size).to eq(1)
      expect(deliveries.last.to).to eq(['angler@example.com'])
      expect(deliveries.last.subject).to eq('Your profile photo on Spot2Fish was removed')
      expect(Report.count).to eq(0)
    end

    it 'is left alone, with no email, when the image is below the threshold' do
      stub_content_safety(severity: ContentModerationService::DEFAULT_THRESHOLD - 1)
      user
      deliveries.clear

      expect { upload_and_moderate(user, :avatar) }.not_to have_enqueued_job(ActiveStorage::PurgeJob)

      expect(deliveries).to be_empty
    end

    it 'fails open on an Azure outage: nothing purged, nobody emailed, Sentry told' do
      stub_content_safety(status: 503)
      user
      deliveries.clear

      expect { upload_and_moderate(user, :avatar) }.not_to have_enqueued_job(ActiveStorage::PurgeJob)

      expect(deliveries).to be_empty
      expect(Sentry).to have_received(:capture_exception)
        .with(instance_of(ContentModerationService::Error), extra: { unscreened_photo: "User##{user.id} avatar" }).once
    end

    it 'never screens a trusted preset avatar' do
      stub_content_safety(severity: 6)
      user.skip_photo_moderation = true

      upload_and_moderate(user, :avatar)

      expect(screened_requests).to be_empty
      expect(user.avatar).to be_attached
    end

    it 'enqueues moderation with the record class, id and attachment name' do
      stub_content_safety
      attach_image(user, :avatar)

      expect(enqueued_moderations).to eq([['User', user.id, 'avatar']])
    end

    it 'has already stored the image by the time moderation is enqueued' do
      stored_at_enqueue = nil
      allow(ModeratePhotoJob).to receive(:perform_later) do
        stored_at_enqueue = user.avatar.blob.service.exist?(user.avatar.blob.key)
      end

      attach_image(user, :avatar)

      expect(stored_at_enqueue).to be(true)
    end
  end

  describe 'an unsafe post photo' do
    let!(:admin) { create(:user, :admin) }
    let(:author) { create(:user, email: 'author@example.com') }

    it 'hides the post behind a system report and emails the author once' do
      stub_content_safety(severity: 6)
      post = create(:post, user: author)
      deliveries.clear

      upload_and_moderate(post, :photo)

      expect(post.reload).to be_under_review
      expect(Post.not_under_review).not_to include(post)
      report = post.reports.pending.sole
      expect(report.user).to eq(admin)
      expect(report.reason).to eq('Auto-flagged (image): Sexual (6)')
      expect(deliveries.size).to eq(1)
      expect(deliveries.last.to).to eq(['author@example.com'])
      expect(deliveries.last.subject).to eq('Your post on Spot2Fish is under review')
    end

    it 'does not email the author again when the same photo is screened twice' do
      stub_content_safety(severity: 6)
      post = upload_and_moderate(create(:post, user: author), :photo)
      deliveries.clear

      ModeratePhotoJob.new.perform('Post', post.id, 'photo')

      expect(post.reports.count).to eq(1)
      expect(deliveries).to be_empty
    end

    it 'leaves a safe photo visible and sends nothing' do
      stub_content_safety(severity: 0)
      post = create(:post, user: author)
      deliveries.clear

      upload_and_moderate(post, :photo)

      expect(post.reload).not_to be_under_review
      expect(deliveries).to be_empty
    end
  end

  describe 'a photo too large for Azure as uploaded' do
    let(:author) { create(:user) }

    it 'screens a photo too large for Azure by sending it downscaled' do
      stub_content_safety_limits
      original = TestImages.png(width: 6000, height: 4000, noise: true)
      expect(original.bytesize).to be > 4.megabytes
      post = create(:post, user: author)

      upload_and_moderate(post, :photo, original)

      expect(screened_requests.size).to eq(1)
      expect(PhotoScreening.find_by(blob_id: post.photo.blob.id).status).to eq('safe')
      expect(Sentry).not_to have_received(:capture_exception)
    end
  end
end

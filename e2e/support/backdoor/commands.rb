# frozen_string_literal: true

# The commands e2e/support/backdoor.rb serves, one per public method.
module E2eBackdoor
  COMMANDS = %w[anglers spot spot_visibility post report ai_usage_to_cap failed_sign_ins sign_in_state link_preview
                trip trip_member trip_invites queue catch_reviews showcase email_enrolled
                unsubscribe_link email_preferences bite_history].freeze

  module_function

  # payload: { run:, password:, anglers: [{ key:, admin:, tour:, follows: [keys] }], fish: }
  def anglers(payload)
    Anglers.create(payload)
  end

  # payload: { run:, me_id:, crew_id: } -- the gates' fixed world (showcase.rb).
  def showcase(payload)
    Showcase.create(payload)
  end

  # payload: { user_id:, name:, lat:, long:, visibility:, city:, state:, text: }
  # A city given here skips the geocoding job, so the spot is listed at once.
  def spot(payload)
    owner = User.find(payload.fetch('user_id'))
    spot = owner.spots.build(payload.slice('name', 'lat', 'long', 'visibility', 'city', 'state', 'text')
                                    .merge('user_ids' => [owner.id], 'country' => 'United States'))
    spot.save!
    { id: spot.id, slug: spot.slug }
  end

  # payload: { id:, visibility: } -- the owner changing who can see a spot
  # (the spots journey does this through the edit form).
  def spot_visibility(payload)
    spot = Spot.find(payload.fetch('id'))
    spot.update!(visibility: payload.fetch('visibility'))
    { id: spot.id, slug: spot.slug }
  end

  # payload: { user_id:, body: }
  def post(payload)
    { id: User.find(payload.fetch('user_id')).posts.create!(body: payload.fetch('body')).id }
  end

  # payload: { user_id:, post_id:, reason: } -- what ReportsController#create
  # stores, without the author email (the social journey covers that path).
  def report(payload)
    reporter = User.find(payload.fetch('user_id'))
    report = reporter.reports.create!(reportable: Post.find(payload.fetch('post_id')), reason: payload['reason'])
    { id: report.id }
  end

  # Brings the angler's Skipper usage in the last day up to the per-user cap,
  # with the rows AiController itself writes. The limit is read, never set.
  def ai_usage_to_cap(payload)
    user = User.find(payload.fetch('user_id'))
    used = ThrottleLog.where(user_id: user.id).where(timestamp: 1.day.ago..).count
    missing = [AiController::USER_PROMPT_LIMIT - used, 0].max
    missing.times do
      ThrottleLog.create!(ip: '198.51.100.1', user_id: user.id, path: '/ai/fishing_guide',
                          request_method: 'POST', timestamp: 1.hour.ago)
    end
    { limit: AiController::USER_PROMPT_LIMIT, added: missing }
  end

  # payload: { user_id:, short_of_lock: } -- the failed sign-ins Devise has
  # counted, as if they had been typed: `short_of_lock` attempts before the lock.
  def failed_sign_ins(payload)
    user = User.find(payload.fetch('user_id'))
    user.update_columns(failed_attempts: User.maximum_attempts - payload.fetch('short_of_lock'))
    { failed_attempts: user.failed_attempts, maximum: User.maximum_attempts }
  end

  # payload: { emails: [] } -- whether each address still gets marketing mail,
  # as a member or as a prospect (nil when the address is on neither list).
  def email_enrolled(payload)
    payload.fetch('emails').to_h do |email|
      member = User.find_by('LOWER(email) = ?', email.downcase)
      prospect = EmailProspect.find_by('LOWER(email) = ?', email.downcase)
      [email, (member || prospect)&.email_enrolled]
    end
  end

  # payload: { user_id:, type: } -- the signed /unsubscribe address an email
  # will carry (ApplicationMailer#unsubscribable builds the same link).
  def unsubscribe_link(payload)
    token = User.find(payload.fetch('user_id')).generate_token_for(:unsubscribe)
    { path: Rails.application.routes.url_helpers.unsubscribe_path(token: token, type: payload['type']) }
  end

  # payload: { user_id: } -- the global and per-type email switches.
  def email_preferences(payload)
    User.find(payload.fetch('user_id')).slice(:email_enrolled, :email_opt_outs)
  end

  def sign_in_state(payload)
    user = User.find(payload.fetch('user_id'))
    { failed_attempts: user.failed_attempts, locked: user.access_locked? }
  end

  # UnfurlLinkJob only fetches public hosts (its SSRF guard refuses loopback),
  # so a journey cannot serve it a page. This is the job's own last two steps
  # with the fetched metadata supplied: store it, then broadcast the link card
  # over Action Cable from this separate process, through Redis, to the browser.
  def link_preview(payload)
    post = Post.find(payload.fetch('post_id'))
    post.update!(link_title: payload.fetch('title'), link_description: payload['description'])
    UnfurlLinkJob.new.send(:broadcast_link_card, post)
    { id: post.id }
  end

  # payload: { name:, creator_id:, spots: [names], start_in_days:, end_in_days: }
  # -- a trip of the creator's own spots, days counted from today (UTC). The
  # trips journey makes one through the form; this is for journeys about a
  # trip that already exists.
  def trip(payload)
    creator = User.find(payload.fetch('creator_id'))
    today = Time.current.utc.beginning_of_day
    trip = Trip.create!(name: payload.fetch('name'), creator: creator, user_ids: [creator.id],
                        start_date: today + payload.fetch('start_in_days').days + 9.hours,
                        end_date: today + payload.fetch('end_in_days').days + 17.hours)
    trip.spots << creator.spots.where(name: payload.fetch('spots'))
    { id: trip.id }
  end

  # payload: { name:, member_id: } -- puts an angler on a trip the way an
  # accepted invite once did. Invites are off, so no page can do it.
  def trip_member(payload)
    trip = Trip.find_by!(name: payload.fetch('name'))
    trip.users << User.find(payload.fetch('member_id'))
    { id: trip.id }
  end

  # payload: { name:, emails: [] } -- everything a trip invite would have left behind.
  def trip_invites(payload)
    trip = Trip.find_by(name: payload.fetch('name'))
    {
      exists: trip.present?,
      stored_emails: trip ? trip.trip_emails.pluck(:email) : [],
      members: trip ? trip.users.count : 0,
      accounts_for_invitees: User.where(email: payload.fetch('emails')).count
    }
  end

  # The queue the app is really using, and whether a supervisor is working it.
  def queue(_payload)
    {
      adapter: ActiveJob::Base.queue_adapter_name,
      processes: SolidQueue::Process.pluck(:kind),
      finished: SolidQueue::Job.where.not(finished_at: nil).group(:class_name).count,
      failed: SolidQueue::FailedExecution.count
    }
  end

  # payload: { user_id: } -- what the moderation job did with an angler's catches.
  def catch_reviews(payload)
    User.find(payload.fetch('user_id')).catches.order(:id).map do |angler_catch|
      { id: angler_catch.id, public: angler_catch.public?, under_review: angler_catch.under_review?,
        reasons: angler_catch.reports.pluck(:reason) }
    end
  end
end

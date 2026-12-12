# frozen_string_literal: true

require 'resolv'
require 'ipaddr'

# Fetches Open Graph metadata (title/description/image) for a post's "web" link
# so the feed can render a rich link card. Video links are parsed locally and
# never reach this job. Guards against SSRF by refusing private/loopback hosts,
# and caps timeouts and response size.
#
# Idempotent (re-fetching writes the same metadata), so it is safe to re-run
# after a killed worker. A failed fetch is logged and swallowed as before: an
# arbitrary third-party page that errors is not worth retrying, and the post
# simply keeps its bare link card.
class UnfurlLinkJob < ApplicationJob
  queue_as :default
  # Cosmetic catch-up work: let moderation and notifications go first.
  queue_with_priority 10
  self.recover_after_process_death = true

  MAX_BYTES = 1_000_000
  OPEN_TIMEOUT = 5
  READ_TIMEOUT = 5
  MAX_FIELD = 500

  def perform(post_id)
    post = Post.find_by(id: post_id)
    return unless unfurlable?(post)

    metadata = fetch_metadata(post.link_url)
    return if metadata.blank?

    post.update(metadata)
    broadcast_link_card(post)
  rescue StandardError => e
    # Deliberately not reported to Sentry: third-party pages time out and
    # return junk all day (noise), and the error can quote the link a member
    # posted. The post simply keeps its bare link card.
    Rails.logger.warn("UnfurlLinkJob failed for post #{post_id}: #{e.message}")
  end

  private

  # Push the now-populated link card to anyone viewing the post, replacing the
  # bare URL card that rendered the moment the post was created.
  def broadcast_link_card(post)
    post.broadcast_update_to(
      post,
      target: ActionView::RecordIdentifier.dom_id(post, :link),
      partial: 'posts/link',
      locals: { post: post }
    )
  end

  def unfurlable?(post)
    return false unless post&.link? && post.link_provider == 'web'

    uri = parse_uri(post.link_url)
    uri.present? && safe_remote?(uri)
  end

  def fetch_metadata(url)
    response = HTTParty.get(url, follow_redirects: true, limit: 3,
                                 open_timeout: OPEN_TIMEOUT, read_timeout: READ_TIMEOUT,
                                 headers: { 'User-Agent' => 'Spot2FishBot/1.0 (+https://spot2fish.com)' })
    return {} unless response.success?

    extract_open_graph(response.body.to_s.byteslice(0, MAX_BYTES).to_s)
  end

  def extract_open_graph(html)
    doc = Nokogiri::HTML(html)
    {
      link_title: meta(doc, 'og:title') || doc.at_css('title')&.text&.strip,
      link_description: meta(doc, 'og:description'),
      link_image_url: meta(doc, 'og:image')
    }.compact_blank.transform_values { |value| value.to_s.truncate(MAX_FIELD) }
  end

  def meta(doc, property)
    doc.at_css("meta[property='#{property}']")&.[]('content').presence ||
      doc.at_css("meta[name='#{property}']")&.[]('content').presence
  end

  def parse_uri(url)
    uri = URI.parse(url)
    uri if uri.is_a?(URI::HTTP) && uri.host.present?
  rescue URI::InvalidURIError
    nil
  end

  # SSRF guard: only fetch hosts that resolve exclusively to public addresses.
  def safe_remote?(uri)
    addresses = Resolv.getaddresses(uri.host)
    addresses.any? && addresses.none? { |ip| blocked_ip?(ip) }
  rescue Resolv::ResolvError
    false
  end

  def blocked_ip?(ip)
    addr = IPAddr.new(ip)
    addr.loopback? || addr.private? || addr.link_local?
  rescue IPAddr::Error
    true
  end
end

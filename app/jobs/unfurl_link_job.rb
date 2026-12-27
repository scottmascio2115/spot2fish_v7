# frozen_string_literal: true

# Fetches Open Graph metadata (title/description/image) for a post's "web" link
# so the feed can render a rich link card. Video links are parsed locally and
# never reach this job. The fetch goes through PublicPageFetcher, which refuses
# anything but the public internet (for the link and for every redirect) and
# caps time and response size.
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

  MAX_BYTES = PublicPageFetcher::MAX_BYTES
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
    return false unless post&.previewable_link?

    uri = parse_uri(post.link_url)
    uri.present? && PublicPageFetcher.public_host?(uri.hostname)
  end

  # PublicPageFetcher re-checks the address of the link and of every redirect
  # and connects only to the address it checked.
  def fetch_metadata(url)
    page = PublicPageFetcher.fetch(url)
    # The link may have redirected to a shared catch, which no post may copy.
    return {} if page.nil? || CatchShare.link?(page.url)

    extract_open_graph(page.body, page.url)
  end

  def extract_open_graph(html, page_url)
    doc = Nokogiri::HTML(html)
    {
      link_title: meta(doc, 'og:title') || doc.at_css('title')&.text&.strip,
      link_description: meta(doc, 'og:description'),
      link_image_url: image_url(meta(doc, 'og:image'), page_url)
    }.compact_blank.transform_values { |value| value.to_s.truncate(MAX_FIELD) }
  end

  # The card image is rendered as an <img src>, so only an absolute http(s)
  # URL is kept. A relative og:image is resolved against the page it came
  # from; anything else (data:, javascript:, a bare word the asset helpers
  # would try to look up) is dropped, as is a URL too long to store whole.
  def image_url(value, page_url)
    return if value.blank?

    uri = URI.join(page_url, value.strip)
    uri.to_s if uri.is_a?(URI::HTTP) && uri.host.present? && uri.to_s.length <= MAX_FIELD
  rescue URI::InvalidURIError
    nil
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
end

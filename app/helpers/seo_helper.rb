# frozen_string_literal: true

# SEO head helpers: page titles, canonical URLs, Open Graph/Twitter defaults, and
# JSON-LD structured data. Rendered from app/views/layouts/_meta.html.erb so the
# public marketing pages and the authenticated app share one consistent <head>.
module SeoHelper # rubocop:disable Metrics/ModuleLength -- one small helper per head tag and JSON-LD shape; size only, no split idea filed yet
  BRAND = 'Spot2Fish'
  DEFAULT_TITLE = 'Spot2Fish — A.I. Fishing Guide & Secret Spot Saver'
  DEFAULT_DESCRIPTION =
    'Skipper, your free A.I. fishing guide — plus save your fishing spots ' \
    'straight from Google Maps with Spot2Fish.'

  # "<page> | Spot2Fish" when a view sets content_for(:title); otherwise the
  # brand default. Fixes the previously-dead content_for(:title) (no layout yielded it).
  def page_title
    content_for?(:title) ? "#{content_for(:title)} | #{BRAND}" : DEFAULT_TITLE
  end

  def meta_description_text
    content_for?(:meta_description) ? content_for(:meta_description) : DEFAULT_DESCRIPTION
  end

  # Distinct from the <title>: OG/Twitter title. Defaults to the page title.
  def og_title
    content_for?(:og_title) ? content_for(:og_title) : page_title
  end

  # Self-referential canonical with query params stripped (avoids duplicate-content
  # variants like ?page= / ?seed=). Overridable per page via content_for(:canonical).
  def canonical_url
    return content_for(:canonical) if content_for?(:canonical)

    request.base_url + request.path
  end

  def og_image_url
    content_for?(:og_image) ? content_for(:og_image) : image_url('logo_black.png')
  end

  def json_ld(data)
    return if data.blank?

    # to_json escapes <, > and & (ActiveSupport's escape_html_entities_in_json),
    # so the payload cannot close the script tag.
    content_tag(:script, raw(data.to_json), type: 'application/ld+json') # rubocop:disable Rails/OutputSafety -- to_json escapes <, > and & (escape_html_entities_in_json), so the payload cannot close the tag
  end

  # Analytics config, credentials-first with an ENV fallback (works whether the
  # value lives in Rails credentials or the host environment). Rendered only in
  # production by _analytics.html.erb.
  def ga_measurement_id
    Rails.application.credentials.GA_MEASUREMENT_ID.presence || ENV['GA_MEASUREMENT_ID'].presence
  end

  def plausible_domain
    Rails.application.credentials.PLAUSIBLE_DOMAIN.presence || ENV['PLAUSIBLE_DOMAIN'].presence
  end

  # --- Structured-data builders (return Hashes; wrap with json_ld) --------------

  def organization_schema
    {
      '@context': 'https://schema.org',
      '@type': 'Organization',
      name: BRAND,
      url: root_url,
      logo: image_url('logo_black.png'),
      description: DEFAULT_DESCRIPTION
    }
  end

  # Enables a sitelinks search box in Google. Target points at the public
  # fishing-spot directory's name filter.
  def website_schema
    {
      '@context': 'https://schema.org',
      '@type': 'WebSite',
      name: BRAND,
      url: root_url,
      potentialAction: sitelinks_search_action
    }
  end

  def software_application_schema
    {
      '@context': 'https://schema.org',
      '@type': 'SoftwareApplication',
      name: BRAND,
      applicationCategory: 'LifestyleApplication',
      operatingSystem: 'Web, iOS, Android',
      url: root_url,
      description: DEFAULT_DESCRIPTION,
      offers: { '@type': 'Offer', price: '0', priceCurrency: 'USD' }
    }
  end

  # faqs: Array of { question:, answer: } — the same source that renders the
  # visible accordion, so schema and page text never drift.
  def faq_page_schema(faqs)
    {
      '@context': 'https://schema.org',
      '@type': 'FAQPage',
      mainEntity: faqs.map { |faq| faq_question(faq) }
    }
  end

  # Uses display_lat/long with a nil viewer — exact for verified house spots,
  # fuzzed otherwise — so structured data never leaks a user's honey hole.
  def place_schema(spot)
    {
      '@context': 'https://schema.org',
      '@type': 'Place',
      name: spot.name.to_s.titleize,
      url: public_spot_url(spot.slug),
      description: spot.text.presence,
      geo: geo_coordinates(spot),
      address: postal_address(spot)
    }.compact
  end

  # items: Array of [name, url] pairs, in order from root to current page.
  def breadcrumb_schema(items)
    {
      '@context': 'https://schema.org',
      '@type': 'BreadcrumbList',
      itemListElement: items.each_with_index.map do |(name, url), index|
        { '@type': 'ListItem', position: index + 1, name: name, item: url }
      end
    }
  end

  private

  def sitelinks_search_action
    {
      '@type': 'SearchAction',
      target: {
        '@type': 'EntryPoint',
        urlTemplate: "#{public_spots_url}?q={search_term_string}"
      },
      'query-input': 'required name=search_term_string'
    }
  end

  def faq_question(faq)
    {
      '@type': 'Question',
      name: faq[:question],
      acceptedAnswer: { '@type': 'Answer', text: faq[:answer] }
    }
  end

  def geo_coordinates(spot)
    {
      '@type': 'GeoCoordinates',
      latitude: spot.display_lat(nil),
      longitude: spot.display_long(nil)
    }
  end

  def postal_address(spot)
    return if spot.city.blank? && spot.state.blank?

    {
      '@type': 'PostalAddress',
      addressLocality: spot.city,
      addressRegion: spot.state,
      addressCountry: spot.country
    }.compact
  end
end

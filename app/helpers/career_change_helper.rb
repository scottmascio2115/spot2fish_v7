# frozen_string_literal: true

# Renders the 2014 pages in CareerChangeEntry.
module CareerChangeHelper
  CAREER_CHANGE_TITLE = 'Well Now I Know'

  def career_change_html(html)
    sanitize(html, tags: %w[p ol li a em mark br pre code], attributes: %w[href id])
  end

  # "February 24 to 28, 2014", "March 31 to April 4, 2014"
  def career_change_dates(entry)
    last = entry.to.strftime(entry.from.month == entry.to.month ? '%-d, %Y' : '%B %-d, %Y')
    "#{entry.from.strftime('%B %-d')} to #{last}"
  end

  # The first sentences of a week, for its search result.
  def career_change_description(entry)
    truncate("Written in 2014, the year I went from trader to developer. #{entry.text.squish}",
             length: 160, separator: ' ', escape: false)
  end

  # dateCreated, not datePublished: the page is new here, the words are from 2014.
  def career_change_schema(entry)
    {
      '@context': 'https://schema.org',
      '@type': 'BlogPosting',
      headline: entry.title,
      dateCreated: entry.to.iso8601,
      mainEntityOfPage: career_change_entry_url(entry.slug),
      author: { '@type': 'Person', name: 'Scott Mascio', url: AgenticFlowsHelper::LINKEDIN_URL }
    }
  end
end

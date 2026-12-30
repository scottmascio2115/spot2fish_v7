# frozen_string_literal: true

# Renders Scott's story (CareerChangeStory), its posts (CareerChangePost) and
# his 2014 pages (CareerChangeEntry).
module CareerChangeHelper
  CAREER_CHANGE_TITLE = 'Trader to Developer'
  BOOK_URL = 'https://www.oreilly.com/library/view/apprenticeship-patterns/9780596806842/'
  ORIGINAL_SITE_URL = 'https://github.com/scottmascio2115/My_Apprenticeship_Patterns'

  def career_change_html(html)
    sanitize(html, tags: %w[p ol li a em mark br pre code], attributes: %w[href id])
  end

  # "February 24 to 28, 2014", "March 31 to April 4, 2014"
  def career_change_dates(entry)
    last = entry.to.strftime(entry.from.month == entry.to.month ? '%-d, %Y' : '%B %-d, %Y')
    "#{entry.from.strftime('%B %-d')} to #{last}"
  end

  # The same dates the way his menu wrote them in 2014: "Feb-24 : Feb-28", "March-31 : April-4"
  def career_change_2014_dates(entry)
    [entry.from, entry.to].map { |day| day.strftime('%B-%-d').sub('February', 'Feb') }.join(' : ')
  end

  # The first sentences of a week, for its search result.
  def career_change_description(entry)
    truncate("Written in 2014, the year I went from trader to developer. #{entry.text.squish}",
             length: 160, separator: ' ', escape: false)
  end

  def career_change_post_schema(post)
    {
      '@context': 'https://schema.org',
      '@type': 'BlogPosting',
      headline: post.title,
      description: post.summary,
      datePublished: post.date&.iso8601,
      mainEntityOfPage: career_change_entry_url(post.slug),
      author: { '@type': 'Person', name: 'Scott Mascio', url: AgenticFlowsHelper::LINKEDIN_URL }
    }.compact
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

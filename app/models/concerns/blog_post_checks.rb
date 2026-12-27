# frozen_string_literal: true

# What makes a blog post fit to publish (BlogPost#problems). Its spec runs this
# over content/blog/; pages never do.
module BlogPostChecks
  # A path in backticks, as in `bin/voice-check draft.md` (globs are left alone).
  NAMED_FILE = %r{`((?:app|bin|config|db|docs|e2e|lib|script|spec|work)/[\w./-]+)(?: [^`]*)?`}
  # Scott, 2026-12-26: a post teaches people, it doesn't only show off what was
  # done. From that day on it has numbered steps or a code example to try.
  TEACHES_SINCE = Date.new(2026, 12, 26)
  SOMETHING_TO_TRY = /^(?:1\. |```)/

  # What is wrong with the post, if anything (checked by its spec, not at render).
  def problems
    text_problems + tag_problems + nothing_to_try + image_problems + (published? ? missing_files + dead_links : [])
  end

  private

  def text_problems
    out = []
    out << 'slug must be lowercase words joined by dashes' unless BlogPost::SLUG.match?(slug)
    out << 'title is missing' if title.blank?
    out << 'summary is missing' if summary.blank?
    out << "sections must be exactly: #{BlogPost::SECTIONS.join(', ')}" unless headings == BlogPost::SECTIONS
    out
  end

  def nothing_to_try
    return [] if date < TEACHES_SINCE || body.match?(SOMETHING_TO_TRY)

    ['gives the reader nothing to try: add numbered steps or a code example']
  end

  def missing_files
    body.scan(NAMED_FILE).flatten.uniq.reject { |file| Rails.root.join(file).exist? }
        .map { |file| "names #{file}, which is not in the repository" }
  end

  def dead_links
    (body.scan(%r{\]\(/blog/([a-z0-9-]+)\)}).flatten.uniq - self.class.published(File.dirname(path)).map(&:slug))
      .map { |slug| "links /blog/#{slug}, which is not a published post" }
  end

  def tag_problems
    return ['has no tags: add one or more from BlogPost::TAGS'] if tags.empty?

    (tags - BlogPost::TAGS.keys).map { |tag| "tag #{tag} is not in BlogPost::TAGS" }
  end

  def image_problems
    image_paths.flat_map do |image|
      [("image #{image} is not under /blog/#{slug}/" unless image.start_with?("/blog/#{slug}/")),
       ("image #{image} is missing from public/" unless Rails.public_path.join(image.delete_prefix('/')).file?)]
    end.compact
  end
end

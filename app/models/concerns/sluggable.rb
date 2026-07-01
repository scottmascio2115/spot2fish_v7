# frozen_string_literal: true

# SEO slugs for public spots. Only public spots are crawlable (/fishing-spots/:slug)
# so only they get a slug; the slug is immutable once set, since regenerating would
# break already-indexed URLs. Requires an including model with a `slug` column, a
# `name`, an optional `state`, and a `public_spot?` predicate.
module Sluggable
  extend ActiveSupport::Concern

  included do
    before_validation :assign_slug, if: :needs_slug?
  end

  # Populate a missing slug for a public record. Used by the backfill task (run
  # after geocoding, so state is available). No-op once a slug exists.
  def ensure_slug!
    return if slug.present? || !public_spot?

    update_column(:slug, generate_unique_slug)
  end

  private

  def needs_slug?
    public_spot? && slug.blank?
  end

  def assign_slug
    self.slug = generate_unique_slug
  end

  # "name state" parameterized, e.g. "santa-monica-pier-california". Falls back to
  # the name alone when the record hasn't been geocoded yet, then to "spot".
  # Appends -2, -3… on collision (guarded by the unique index).
  def generate_unique_slug
    base = [name, state].select(&:present?).join(' ').parameterize.presence || 'spot'
    candidate = base
    suffix = 2
    while self.class.where.not(id: id).exists?(slug: candidate)
      candidate = "#{base}-#{suffix}"
      suffix += 1
    end
    candidate
  end
end

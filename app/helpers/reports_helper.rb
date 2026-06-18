# frozen_string_literal: true

module ReportsHelper
  # The author of a reported record. Post/Catch/Comment belong to a single user;
  # a Spot has many owners, so fall back to its first.
  def reported_content_author(reportable)
    reportable.respond_to?(:user) ? reportable.user : reportable.users.first
  end

  # A short, human-readable preview of any reportable type for the moderation
  # queue. Falls back to a placeholder when there's no text to show.
  def reported_content_preview(reportable)
    text =
      case reportable
      when Post    then reportable.body.presence || reportable.link_url.presence
      when Comment then reportable.body
      when Catch   then [reportable.fish&.name, reportable.notes.presence].compact.join(' — ')
      else capitalize_name(reportable.name) # Spot
      end

    truncate(text.presence || '(photo / no text)', length: 200)
  end
end

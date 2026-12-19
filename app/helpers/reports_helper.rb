# frozen_string_literal: true

module ReportsHelper
  # The author of a reported record. Post/Catch/Comment belong to a single user;
  # a Spot has many owners, so fall back to its first. The moderation queue
  # batches these for the whole page (@report_queue, a ReportQueuePreload).
  def reported_content_author(reportable)
    return @report_queue.author_of(reportable) if @report_queue

    reportable.respond_to?(:user) ? reportable.user : reportable.users.first
  end

  # Is this author blocked from posting (too much content under review)?
  def reported_author_suspended?(author)
    @report_queue ? @report_queue.suspended?(author) : author.posting_suspended?
  end

  # A short, human-readable preview of any reportable type for the moderation
  # queue. Falls back to a placeholder when there's no text to show.
  def reported_content_preview(reportable)
    truncate(reportable_preview_text(reportable).presence || '(photo / no text)', length: 200)
  end

  private

  def reportable_preview_text(reportable)
    case reportable
    when Post    then reportable.body.presence || reportable.link_url.presence
    when Comment then reportable.body
    when Catch   then [reportable.fish.name, reportable.notes.presence].compact.join(' — ')
    when Trophy  then trophy_preview(reportable)
    when SpotReport then spot_report_preview(reportable)
    else capitalize_name(reportable.name) # Spot
    end
  end

  # Bite, note and ice thickness, e.g. "Hot — Perch on the drop-off — Ice 6.5 in".
  def spot_report_preview(report)
    ice = report.ice_thickness_in
    ice &&= "Ice #{number_with_precision(ice, precision: 1, strip_insignificant_zeros: true)} in"
    [SpotReport::BITE_LABELS[report.bite], report.note, ice].compact.join(' — ')
  end

  # Trophy has no free text — describe the record it represents instead.
  def trophy_preview(trophy)
    category = trophy.length? ? 'Longest' : 'Heaviest'
    "#{category} #{capitalize_name(trophy.fish.name)} — #{trophy.value} #{trophy.unit}"
  end
end

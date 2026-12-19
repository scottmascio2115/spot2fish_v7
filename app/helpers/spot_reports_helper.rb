# frozen_string_literal: true

# Display helpers for bite reports (S2F-090): the reporter's own list on the
# spot page, and the crew panel (S2F-091). Plain text only: a note is never
# html_safe, and the ice thickness is always the angler's word, never a
# statement that the ice is safe.
module SpotReportsHelper
  ICE_DISCLAIMER = 'Not a safety guarantee. Check ice conditions with your state agency before going out.'
  OWN_LIST_LIMIT = 10

  def bite_label(report)
    SpotReport::BITE_LABELS.fetch(report.bite)
  end

  # "Today", "Yesterday", else "Dec 14", in the app's time zone (UTC).
  def bite_report_date(report)
    day = report.created_at.in_time_zone.to_date
    today = Time.zone.today
    return 'Today' if day == today
    return 'Yesterday' if day == today.yesterday

    day.strftime('%b %-d')
  end

  # The crew panel's age (S2F-091): "today" for the current day in the app's
  # time zone (UTC), else "2 days ago".
  def bite_report_age(report)
    return 'today' if report.created_at.in_time_zone.to_date == Time.zone.today

    "#{time_ago_in_words(report.created_at)} ago"
  end

  # "Ice: 6.5 in (angler-reported, Dec 17)" and the state-agency line, or nil
  # for a report without an ice thickness.
  def ice_line(report)
    return if report.ice_thickness_in.nil?

    inches = number_with_precision(report.ice_thickness_in, precision: 1, strip_insignificant_zeros: true)
    date = report.created_at.in_time_zone.strftime('%b %-d')
    content_tag(:div, class: 'm3-bite-report__ice') do
      safe_join([
                  content_tag(:p, "Ice: #{inches} in (angler-reported, #{date})", class: 'm3-bite-report__ice-line'),
                  content_tag(:p, ICE_DISCLAIMER, class: 'm3-bite-report__ice-disclaimer')
                ])
    end
  end

  # The viewer's own reports at `spot`, newest first, at most OWN_LIST_LIMIT,
  # with the ids of those under review: two queries, whatever the count.
  def own_bite_reports(spot, viewer = current_user)
    reports = viewer.spot_reports.where(spot:).order(created_at: :desc, id: :desc).limit(OWN_LIST_LIMIT).to_a
    under_review = Report.pending.where(reportable_type: 'SpotReport', reportable_id: reports.map(&:id))
                         .pluck(:reportable_id)
    [reports, under_review.to_set]
  end
end

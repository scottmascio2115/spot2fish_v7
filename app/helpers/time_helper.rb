# frozen_string_literal: true

module TimeHelper
  def format_time_to_et(time)
    return nil unless time

    eastern_time = time.in_time_zone('Eastern Time (US & Canada)')
    eastern_time.strftime('%B %d, %Y %I:%M %p %Z')
  end
end

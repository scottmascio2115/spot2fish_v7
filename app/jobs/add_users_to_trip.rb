# frozen_string_literal: true

class LogJob
  include SuckerPunch::Job

  def perform(event)
    Log.new(event).track
  end
end

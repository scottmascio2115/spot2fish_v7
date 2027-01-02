# frozen_string_literal: true

# "Your baits" (S2F-250, flag my_baits): what each bait in the signed-in
# angler's own logbook has caught. It reads no params, so there is no one
# else's page to ask for.
class MyBaitsController < ApplicationController
  # With the flag off a plain 404 (the app-wide record_not_found would redirect).
  def show
    unless FeatureFlag.enabled?(:my_baits, current_user)
      return render 'errors/not_found', status: :not_found, formats: :html
    end

    MyBaits.mark_shown!(current_user)
    @my_baits = MyBaits.new(current_user)
  end
end

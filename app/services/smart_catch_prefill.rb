# frozen_string_literal: true

# What the smart catch form prefilled on a new catch (S2F-101): the spot id
# and bait it opened with, carried as strings in the form's top-level
# prefill[spot_id] and prefill[bait] hidden fields, and whether a saved catch
# kept them. Only those two keys are read, and only as strings; the spot id is
# compared, never looked up or shown, so it cannot probe other spots.
class SmartCatchPrefill
  attr_reader :spot_id, :bait

  # nil unless the request carried a hash with both keys as strings (a
  # string, an array, a lone key or a nested value is ignored).
  def self.from_params(raw)
    return unless raw.is_a?(ActionController::Parameters)

    spot_id = raw[:spot_id]
    bait = raw[:bait]
    new(spot_id: spot_id, bait: bait) if spot_id.is_a?(String) && bait.is_a?(String)
  end

  def self.from_catch(catch_record)
    new(spot_id: catch_record.spot_id.to_s, bait: catch_record.bait_used.to_s)
  end

  def initialize(spot_id:, bait:)
    @spot_id = spot_id
    @bait = bait
  end

  def to_h
    { spot_id: spot_id, bait: bait }
  end

  def logged_via_for(catch_record)
    kept = catch_record.spot_id.to_s == spot_id && catch_record.bait_used.to_s.strip == bait.strip
    kept ? 'smart_form_kept' : 'smart_form_changed'
  end
end

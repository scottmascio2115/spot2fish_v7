# frozen_string_literal: true

# "Your 24-inch walleye record was just beaten": tells an angler another
# angler's catch took their Trophy Case record. Sent by TrophyBeatenNoticeJob
# (deliver_later, so the queued job holds GlobalIDs, never an address).
#
# Privacy: the email names the species, the category and both measurements
# only. It never reads either catch's spot (no name, city, state or
# coordinates) or the new holder (no name), and links to the Trophy Case
# index, not the trophy's page, which 404s if the new record goes under review.
#
# Typed opt-out: trophy_beaten (EmailPreferences::TYPES), always carried.
class TrophyBeatenMailer < ApplicationMailer
  def record_beaten(recipient, trophy, previous_catch)
    assign_copy(trophy, previous_catch)
    @trophy_case_url = trophy_case_url

    unsubscribable(recipient, type: :trophy_beaten)
    mail(to: recipient.email, subject: "Your #{@previous_measure} #{@species} record was just beaten")
  end

  private

  # Shared with the push (TrophyBeatenNotice::Copy), so both say the same.
  def assign_copy(trophy, previous_catch)
    copy = TrophyBeatenNotice::Copy.new(trophy, previous_catch)
    @species = copy.species
    @trophy_title = copy.trophy_title
    @previous_measure = copy.previous_measure
    @new_measure = copy.new_measure
  end

  def trophy_case_url
    site = URI.parse(Rails.configuration.x.mailer_site_url)
    trophies_url(host: site.host, port: site.port, protocol: site.scheme)
  end
end

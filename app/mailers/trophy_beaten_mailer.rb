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
  include ActionView::Helpers::NumberHelper

  CATEGORY_TITLES = { 'length' => 'Longest', 'weight' => 'Heaviest' }.freeze
  UNIT_WORDS = { 'length' => 'inch', 'weight' => 'pound' }.freeze

  def record_beaten(recipient, trophy, previous_catch)
    assign_copy(trophy, previous_catch)
    @trophy_case_url = trophy_case_url

    unsubscribable(recipient, type: :trophy_beaten)
    mail(to: recipient.email, subject: "Your #{@previous_measure} #{@species} record was just beaten")
  end

  private

  def assign_copy(trophy, previous_catch)
    category = trophy.category
    species = trophy.fish.name
    @species = species.downcase
    @trophy_title = "#{CATEGORY_TITLES.fetch(category)} #{species}"
    @previous_measure = measure(previous_catch.public_send(category), category)
    @new_measure = measure(trophy.value, category)
  end

  # "24-inch", "5.2-pound": one decimal at most, no trailing ".0".
  def measure(value, category)
    amount = number_with_precision(value, precision: 1, strip_insignificant_zeros: true)
    "#{amount}-#{UNIT_WORDS.fetch(category)}"
  end

  def trophy_case_url
    site = URI.parse(Rails.configuration.x.mailer_site_url)
    trophies_url(host: site.host, port: site.port, protocol: site.scheme)
  end
end

# frozen_string_literal: true

require 'httparty'

class AzureService
  include HTTParty

  GROUNDING_PROMPT = <<~PROMPT.squish
    You are a seasoned fishing guide, skilled in identifying top fishing spots,
    mastering various fishing techniques, and selecting the best lures for freshwater
    and saltwater fishing. Provide detailed tips and advice exclusively about fishing.
    If the content is unrelated to fishing, respond with 'Not fishing related.'
    Summarize your responses to 150 words or less.
  PROMPT

  # rubocop:disable Metrics/MethodLength
  def generate_text(message)
    messages = [{ role: 'system', content: GROUNDING_PROMPT }]
    messages << { role: 'user', content: message }
    options = {
      headers: {
        'Content-Type' => 'application/json',
        'api-key' => Rails.application.credentials[:azure_api_key]
      },
      body: {
        messages:,
        max_tokens: 150
      }.to_json
    }
    url = Rails.application.credentials[:azure_url]
    response = self.class.post(url, options)
    parsed_json = JSON.parse(response.body)
    parsed_json['choices'][0]['message']['content']
  end
  # rubocop:enable Metrics/MethodLength
end

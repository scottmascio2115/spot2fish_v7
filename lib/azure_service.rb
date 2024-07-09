# frozen_string_literal: true

require 'httparty'

class AzureService
  include HTTParty

  GROUNDING_PROMPT = <<~PROMPT.squish
    You are an experienced fishing guide
    with expertise in identifying prime fishing spots,
    mastering diverse fishing techniques,
    and choosing the best lures for both freshwater and saltwater fishing.
    Provide detailed tips and advice exclusively related to fishing.
    If a question is clearly unrelated to fishing,
    respond with 'This is not fishing related.' Keep your responses concise, aiming for 150 words or less.
  PROMPT

  # rubocop:disable Metrics/AbcSize, Metrics/MethodLength
  def generate_text(message)
    messages = [{ role: 'system', content: GROUNDING_PROMPT }]
    messages << { role: 'user', content: message }
    options = {
      headers: {
        'Content-Type' => 'application/json',
        'api-key' => ENV.fetch('azure_api_key', nil) || Rails.application.credentials[:azure_api_key]
      },
      body: {
        messages:,
        max_tokens: 150
      }.to_json
    }
    url = ENV.fetch('azure_url', nil) || Rails.application.credentials[:azure_url]
    response = self.class.post(url, options)
    parsed_json = JSON.parse(response.body)
    parsed_json['choices'][0]['message']['content']
  end
  # rubocop:enable Metrics/AbcSize, Metrics/MethodLength
end

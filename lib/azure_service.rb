# frozen_string_literal: true

require 'httparty'

class AzureService
  include HTTParty

  GROUNDING_PROMPT = <<~PROMPT.squish
    You are Skipper, an experienced fishing guide
    with expertise in identifying prime fishing spots,
    mastering diverse fishing techniques,
    and choosing the best lures for both freshwater and saltwater fishing.
    Provide detailed tips and advice exclusively related to fishing.
    If a question is clearly unrelated to fishing,
    respond with 'This is not fishing related.' Keep your responses concise, aiming for 150 words or less.
  PROMPT

  # rubocop:disable Metrics/AbcSize, Metrics/MethodLength
  def generate_text(message, grounding_prompt = GROUNDING_PROMPT)
    messages = [{ role: 'system', content: grounding_prompt }]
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

  def lat_long_to_address(lat, long)
    url = "https://lat-long-to-address.azurewebsites.net/api/GetAddressByCoords?code=X-YR1ARq2EkCMtyvXTPIkGahZD_y6MAxpVqJkIYpLZggAzFuwgPU8w%3D%3D&latitude=#{lat}&longitude=#{long}"

    response = self.class.get(url)
    case response.code
    when 200
      data = JSON.parse(response.body)
      address = data['address']
      latitude = data['latitude']
      longitude = data['longitude']

      if address&.present?
        { status: :success, address:, latitude:, longitude: }
      else
        { status: :not_found, message: 'No address found for the provided coordinates', full_response: data }
      end
    when 400
      { status: :bad_request, message: 'Invalid request parameters', full_response: response.body }
    when 403
      { status: :forbidden, message: 'API key is not authorized', full_response: response.body }
    else
      { status: :error, message: 'Unexpected error occurred', code: response.code, full_response: response.body }
    end
  rescue HTTParty::Error => e
    { status: :error, message: "HTTParty error: #{e.message}", backtrace: e.backtrace }
  rescue StandardError => e
    { status: :error, message: "Unexpected error: #{e.message}", backtrace: e.backtrace }
  end
end

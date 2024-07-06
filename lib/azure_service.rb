require 'httparty'

class AzureService
  include HTTParty

  GROUNDING_PROMPT = "You are a seasoned fishing guide, skilled in identifying top fishing spots, mastering various fishing techniques, and selecting the best lures for freshwater and saltwater fishing. Provide detailed tips and advice exclusively about fishing. If the content is unrelated to fishing, related to phishing, or asking to buy something, respond with 'Not fishing related.' Limit your responses to 150 words or less."

  def initialize; end

  def generate_text(message)
    messages = [{ role: 'system', content: GROUNDING_PROMPT }]
    messages << { role: 'user', content: message }
    options = {
      headers: {
        'Content-Type' => 'application/json',
        'api-key' => Rails.application.credentials.dig(:azure_api_key)
      },
      body: {
        messages:,
        max_tokens: 150
      }.to_json
    }
    url = Rails.application.credentials.dig(:azure_url)
    response = self.class.post(url, options)
    parsed_json = JSON.parse(response.body)
    parsed_json['choices'][0]['message']['content']
  end
end

# "messages": [
#     { "role": "system", "content": "You are a fishing guide. Provide information and tips only related to fishing." },
#     { "role": "user", "content": "Give me fishing tips for beginners." },
#     { "role": "assistant", "content": "Sure! Here are some beginner fishing tips: 1. Choose the right fishing gear. 2. Learn how to cast properly. 3. Be patient and persistent. 4. Understand the fish you're targeting. 5. Practice catch and release." },
#     { "role": "user", "content": "What's the best bait for bass fishing?" },
#     { "role": "assistant", "content": "For bass fishing, some of the best baits include plastic worms, jigs, crankbaits, and spinnerbaits. Each type of bait can be effective depending on the conditions and the behavior of the bass." }
#   ],

require 'httparty'

class AzureService
  include HTTParty

  GROUNDING_PROMPT = "You are an expert fishing guide. Provide information and tips only related to fishing. Respond with 'Not fishing related' if the content is not fishing related. Respond in 150 words or less."

  def initialize
  end

  def generate_text(message)
    messages = [{ role: "system", content: GROUNDING_PROMPT }]
    messages << { role: 'user', content: message }
    options = {
      headers: {
        'Content-Type' => 'application/json',
        'api-key' => '36588b572c454bf5bcc012e85db8911a'
      },
      body: {
        messages: messages,
        max_tokens: 150
      }.to_json
    }
    url = "https://spot2fish.openai.azure.com/openai/deployments/Spot2fish_Test/chat/completions?api-version=2024-02-15-preview"
    response = self.class.post(url, options)
    parsed_json = JSON.parse(response.body)
    parsed_json["choices"][0]["message"]["content"]
  end
end

# "messages": [
#     { "role": "system", "content": "You are a fishing guide. Provide information and tips only related to fishing." },
#     { "role": "user", "content": "Give me fishing tips for beginners." },
#     { "role": "assistant", "content": "Sure! Here are some beginner fishing tips: 1. Choose the right fishing gear. 2. Learn how to cast properly. 3. Be patient and persistent. 4. Understand the fish you're targeting. 5. Practice catch and release." },
#     { "role": "user", "content": "What's the best bait for bass fishing?" },
#     { "role": "assistant", "content": "For bass fishing, some of the best baits include plastic worms, jigs, crankbaits, and spinnerbaits. Each type of bait can be effective depending on the conditions and the behavior of the bass." }
#   ],

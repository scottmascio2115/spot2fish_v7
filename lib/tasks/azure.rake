# frozen_string_literal: true

namespace :azure do
  desc 'Check connectivity to Azure OpenAI, Content Safety, and Blob Storage'
  task healthcheck: :environment do
    require Rails.root.join('lib/azure_healthcheck')

    badges = { ok: '[ OK ]', fail: '[FAIL]', skip: '[SKIP]' }
    results = AzureHealthcheck.run

    results.each do |r|
      puts format('%<badge>s  %<label>-16s %<ms>6dms  %<detail>s',
                  badge: badges.fetch(r[:status]), label: r[:label], ms: r[:ms], detail: r[:detail])
    end

    abort('azure:healthcheck failed') if results.any? { |r| r[:status] == :fail }
  end
end

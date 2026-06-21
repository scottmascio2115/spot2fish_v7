# frozen_string_literal: true

require 'securerandom'
require 'digest'
require 'stringio'
require 'erb'
require 'yaml'

# Connectivity probes for the three Azure services this app depends on:
# Azure OpenAI (AzureService), Content Safety (ContentModerationService) and
# Blob Storage (the ActiveStorage :microsoft service). Each probe returns a short
# detail string on success, the sentinel :skipped when that service isn't
# configured, or raises on failure. `run` wraps them with timing + error capture
# and returns structured results; presentation and process exit live in the
# `azure:healthcheck` rake task so this module stays unit-testable.
module AzureHealthcheck
  module_function

  # @return [Array<Hash>] one { label:, status:, detail:, ms: } per service.
  def run
    [
      ['Azure OpenAI', method(:openai)],
      ['Content Safety', method(:content_safety)],
      ['Blob Storage', method(:blob)]
    ].map { |label, probe| measure(label, &probe) }
  end

  def measure(label)
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    detail = yield
    status = detail == :skipped ? :skip : :ok
    detail = 'not configured' if status == :skip
    { label:, status:, detail:, ms: elapsed_ms(started) }
  rescue StandardError => e
    { label:, status: :fail, detail: "#{e.class}: #{e.message}", ms: elapsed_ms(started) }
  end

  def openai
    return :skipped unless azure_openai_configured?

    reply = AzureService.new.generate_text('Reply with one word: pong')
    "responded: #{reply.to_s.strip[0, 40]}"
  end

  def content_safety
    return :skipped unless ContentModerationService.configured?

    bytes = File.binread(Rails.root.join('public/icon.png'))
    result = ContentModerationService.new.analyze_image(bytes)
    "analyzed sample image (safe=#{result.safe?})"
  end

  def blob
    return :skipped unless azure_storage_configured?

    service = microsoft_service
    key = "healthcheck/#{SecureRandom.uuid}"
    data = "azure-healthcheck-#{Time.now.to_i}"
    service.upload(key, StringIO.new(data), checksum: Digest::MD5.base64digest(data))
    roundtrip_ok = service.download(key) == data
    roundtrip_ok ? "round-trip upload/download/delete OK (#{service.container})" : 'round-trip content mismatch'
  ensure
    service&.delete(key) if defined?(key) && key
  end

  # --- helpers -------------------------------------------------------------

  def azure_openai_configured?
    cred(:azure_url).present? && cred(:azure_api_key).present?
  end

  def azure_storage_configured?
    Rails.application.credentials.dig(:azure_storage, :storage_account_name).present? &&
      Rails.application.credentials.dig(:azure_storage, :storage_access_key).present?
  end

  # storage.yml is keyed by service name (not environment), so config_for returns
  # nil — parse it directly through ERB+YAML and hand the whole hash to configure.
  def microsoft_service
    raw = ERB.new(File.read(Rails.root.join('config/storage.yml'))).result
    configs = YAML.safe_load(raw, aliases: true)
    ActiveStorage::Service.configure(:microsoft, configs)
  end

  def cred(key)
    ENV.fetch(key.to_s, nil) || Rails.application.credentials[key]
  end

  def elapsed_ms(started)
    ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000).round
  end
end

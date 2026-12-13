# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ContentModerationService::PermanentError do
  it 'is a subclass of ContentModerationService::Error' do
    expect(described_class.superclass).to eq(ContentModerationService::Error)
  end

  it 'is caught by `rescue ContentModerationService::Error`' do
    caught = begin
      raise described_class.new('refused', status: 400, azure_code: 'InvalidImageSize', azure_message: 'Too big.')
    rescue ContentModerationService::Error => e
      e
    end

    expect(caught).to be_a(described_class)
    expect([caught.status, caught.azure_code, caught.azure_message]).to eq([400, 'InvalidImageSize', 'Too big.'])
  end

  it 'is not what a rescue of PermanentError alone catches for a transient Error' do
    expect do
      raise ContentModerationService::Error, 'outage'
    rescue described_class
      nil
    end.to raise_error(ContentModerationService::Error, 'outage')
  end
end

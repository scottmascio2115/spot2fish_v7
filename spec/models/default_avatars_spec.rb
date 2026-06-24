# frozen_string_literal: true

require 'rails_helper'

RSpec.describe DefaultAvatars do
  let(:user) { create(:user) }

  it 'exposes ten preset keys backed by committed PNG files' do
    expect(described_class.keys.size).to eq(10)
    expect(described_class.keys).to all(satisfy { |key| described_class::DIR.join("#{key}.png").exist? })
  end

  describe '.attach' do
    it 'attaches the committed preset and reports success' do
      expect(described_class.attach(user, 'default-04')).to be(true)
      expect(user.avatar).to be_attached
      expect(user.avatar.filename.to_s).to eq('default-04.png')
    end

    it 'ignores an unknown key without attaching' do
      expect(described_class.attach(user, 'not-a-real-key')).to be(false)
      expect(user.avatar).not_to be_attached
    end

    it 'skips photo moderation for the trusted house asset' do
      described_class.attach(user, 'default-04')
      expect(user.skip_photo_moderation).to be(true)
    end
  end
end

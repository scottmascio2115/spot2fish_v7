# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ApplicationController, type: :controller do
  describe '#after_sign_in_path_for' do
    let(:user) { create(:user) }

    context 'when resource is a User' do
      it 'returns the feed path' do
        path = controller.after_sign_in_path_for(user)
        expect(path).to eq(feed_path)
      end
    end
  end
end

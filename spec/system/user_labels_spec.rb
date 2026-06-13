# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'User labels', type: :system, js: true do
  let(:user) { create(:user) }

  before { sign_in_as(user) }

  it 'creates a label' do
    visit new_users_label_path

    fill_in_md 'label_name', with: 'Topwater Bite'
    fill_in_md 'label_description', with: 'early morning blowups'
    click_md_button 'Save'

    expect(page).to have_content('Label was successfully created')
    expect(user.labels.reload.map(&:name)).to include('Topwater Bite')
  end

  it 'deletes a label' do
    label = create(:label, user: user, name: 'Old Label')

    visit new_users_label_path
    click_link "Delete #{label.name.titleize} Label"

    expect(page).to have_no_selector("#label_#{label.id}")
    expect(Label.exists?(label.id)).to be(false)
  end
end

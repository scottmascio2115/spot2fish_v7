# frozen_string_literal: true

require 'rails_helper'

# Traits whose name promises a state other specs rely on. A trait that sets the
# opposite value makes every "does not email unsubscribed members" style spec
# built on it pass vacuously.
RSpec.describe 'User factory traits' do
  it ':not_email_enrolled builds a member who has unsubscribed' do
    expect(create(:user, :not_email_enrolled).email_enrolled).to be(false)
  end

  it 'the default user is enrolled' do
    expect(create(:user).email_enrolled).to be(true)
  end
end

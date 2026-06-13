# frozen_string_literal: true

# Fast, programmatic login for system specs. Warden's test helpers set the
# session directly so we skip driving the (slow) @material/web login form on
# every spec. The dedicated authentication_spec still exercises the real UI.
#
# NOTE: `login_as` does NOT bypass the app's `ensure_eula!` before_action, so
# the user must have `agreed_to_terms: true` (the default :user factory does).
RSpec.configure do |config|
  config.include Warden::Test::Helpers, type: :system

  def sign_in_as(user)
    login_as(user, scope: :user)
  end

  config.after(:each, type: :system) do
    Warden.test_reset!
  end
end

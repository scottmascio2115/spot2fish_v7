# frozen_string_literal: true

module Users
  # Custom Devise registrations controller that enforces the COPPA age gate:
  # applicants under MIN_AGE are turned away before any account or PII is stored.
  class RegistrationsController < Devise::RegistrationsController
    def create
      if too_young?
        redirect_to root_path, alert: "Sorry, you're not eligible to create an account."
        return
      end

      super { |user| user.follow_official_accounts if user.persisted? }
    end

    private

    def build_resource(hash = {})
      super
      resource.age_gated = true
    end

    def too_young?
      birthdate = parse_birthdate(sign_up_params[:birthdate])
      return false if birthdate.nil?

      User.new(birthdate: birthdate).age < User::MIN_AGE
    end

    def parse_birthdate(value)
      return value if value.is_a?(Date)

      Date.parse(value.to_s)
    rescue ArgumentError, TypeError
      nil
    end
  end
end

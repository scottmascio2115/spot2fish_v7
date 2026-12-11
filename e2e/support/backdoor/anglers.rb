# frozen_string_literal: true

module E2eBackdoor
  # Each journey's own anglers. Emails and names carry the run id, so a retry
  # or a second local run never collides with what an earlier one left behind.
  module Anglers
    module_function

    def create(payload)
      run = payload.fetch('run')
      users = payload.fetch('anglers').to_h { |spec| [spec.fetch('key'), angler(run, payload.fetch('password'), spec)] }
      payload.fetch('anglers').each { |spec| follow(users, spec) }

      result = { anglers: users.transform_values { |user| describe(user) } }
      result[:fish] = fish(run) if payload['fish']
      result
    end

    def angler(run, password, spec)
      key = spec.fetch('key')
      user = User.new(email: "j-#{run}-#{key}@example.test", password: password, password_confirmation: password,
                      agreed_to_terms: true, display_name: "#{key.capitalize} #{run}", admin: spec['admin'] == true)
      user.skip_confirmation!
      user.save!
      # The tour's modal overlay intercepts every click on the feed; only the
      # new-angler journey wants to meet it.
      complete_tour(user) unless spec['tour'] == false
      user
    end

    def complete_tour(user)
      AbrahamHistory.create!(creator_id: user.id, controller_name: 'feed', action_name: 'index',
                             tour_name: 'skipper_intro')
    end

    def follow(users, spec)
      Array(spec['follows']).each { |key| users.fetch(spec.fetch('key')).follow(users.fetch(key)) }
    end

    def describe(user)
      { id: user.id, email: user.email, name: user.display_name }
    end

    # A species of the journey's own, so its catches and trophies are not
    # ranked against another journey's.
    def fish(run)
      fish = Fish.create!(name: "Runfish #{run}", water_type: 'freshwater')
      { id: fish.id, name: fish.name, slug: fish.try(:slug) }
    end
  end
end

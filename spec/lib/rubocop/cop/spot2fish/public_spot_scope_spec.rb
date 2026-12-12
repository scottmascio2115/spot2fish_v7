# frozen_string_literal: true

require_relative 'cop_helper'

RSpec.describe RuboCop::Cop::Spot2fish::PublicSpotScope, :config do
  it 'flags any other way into Spot from a controller that inherits BasePublicController' do
    expect_offense(<<~RUBY)
      class PublicSpotsController < BasePublicController
        def index
          @spots = Spot.where(state: params[:state])
                   ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ A signed-out surface reads spots through `Spot.publicly_listed` only, not `Spot.where`.
          @spot = Spot.public_spots.find_by!(slug: params[:slug])
                  ^^^^^^^^^^^^^^^^^ A signed-out surface reads spots through `Spot.publicly_listed` only, not `Spot.public_spots`.
        end
      end
    RUBY
  end

  it 'flags it in a controller that skips sign-in' do
    expect_offense(<<~RUBY)
      class SitemapController < ApplicationController
        skip_before_action :authenticate_user!

        def index
          @spots = Spot.all
                   ^^^^^^^^ A signed-out surface reads spots through `Spot.publicly_listed` only, not `Spot.all`.
        end
      end
    RUBY
  end

  it 'accepts Spot.publicly_listed and constants' do
    expect_no_offenses(<<~RUBY)
      class PublicSpotsController < BasePublicController
        def index
          @spots = Spot.publicly_listed.where(state: params[:state]).limit(Spot::PER_PAGE)
        end
      end
    RUBY
  end

  it 'leaves signed-in controllers alone' do
    expect_no_offenses(<<~RUBY)
      class DiscoverController < ApplicationController
        def index
          @spots = Spot.public_spots.not_under_review
        end
      end
    RUBY
  end
end

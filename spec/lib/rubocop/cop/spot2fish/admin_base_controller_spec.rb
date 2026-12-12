# frozen_string_literal: true

require_relative 'cop_helper'

RSpec.describe RuboCop::Cop::Spot2fish::AdminBaseController, :config do
  it 'flags an admin controller that inherits anything else' do
    expect_offense(<<~RUBY)
      module Admin
        class ExportsController < ApplicationController
                                  ^^^^^^^^^^^^^^^^^^^^^ Admin controllers inherit `Admin::BaseController`, the one place admin access is checked.
        end
      end
    RUBY
  end

  it 'flags an admin controller with no superclass' do
    expect_offense(<<~RUBY)
      class Admin::ExportsController
            ^^^^^^^^^^^^^^^^^^^^^^^^ Admin controllers inherit `Admin::BaseController`, the one place admin access is checked.
      end
    RUBY
  end

  it 'accepts the base controller itself and its children' do
    expect_no_offenses(<<~RUBY)
      module Admin
        class BaseController < ApplicationController
        end

        class ExportsController < BaseController
        end

        class ReportsController < Admin::BaseController
        end
      end
    RUBY
  end
end

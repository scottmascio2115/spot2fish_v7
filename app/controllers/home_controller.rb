# frozen_string_literal: true

class HomeController < ApplicationController
  skip_before_action :authenticate_user!
  skip_before_action :ensure_eula!
  layout 'home'

  def index; end
end

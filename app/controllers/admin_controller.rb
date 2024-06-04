# frozen_string_literal: true

class AdminController < ApplicationController
  before_action :authenticate_user!
  before_action :authorize_admin!

  def index
    # Admin dashboard actions
  end

  private

  def authorize_admin!
    flash.now[:notice] = 'Admin: Access Denied'
    redirect_to(root_path, alert: 'Admin: Access Denied') unless current_user&.admin?
  end
end

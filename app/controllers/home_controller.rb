# frozen_string_literal: true

class HomeController < ApplicationController
  skip_before_action :authenticate_user!
  skip_before_action :ensure_eula!
  layout 'home'

  def index
    @signup_resource ||= User.new
    @login_resource = User.new
  end

  def email
    user = User.find_by(email: params[:email])
    if user
      user.update(email_enrolled: false)
    else
      EmailProspect.find_or_create_by(email: params[:email], email_enrolled: false)
    end
    flash[:notice] = 'You have successfully unsubscribed from our emails.'
    redirect_to root_path
  end

  def email_enroll; end
end

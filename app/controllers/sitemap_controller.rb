# frozen_string_literal: true

class SitemapController < ApplicationController
  skip_before_action :authenticate_user!
  skip_before_action :ensure_eula!

  def index
    @blog_posts = BlogPost.published
    @base_url = request.base_url

    respond_to do |format|
      format.xml
    end
  end
end

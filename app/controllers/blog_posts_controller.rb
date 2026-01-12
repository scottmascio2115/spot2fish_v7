# frozen_string_literal: true

class BlogPostsController < ApplicationController
  skip_before_action :authenticate_user!
  skip_before_action :ensure_eula!, if: :devise_controller?

  def index
    @blog_posts = BlogPost.published
  end

  def show
    @blog_post = BlogPost.find_by!(slug: params[:id])
  end
end

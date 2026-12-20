# frozen_string_literal: true

# Public engineering blog at /blog: Scott's short "problem solved" posts about
# building Spot2Fish (BlogPost, content/blog/). Read-only and identical for
# every visitor, so it is cached like the other public pages.
class BlogController < BasePublicController
  def index
    cache_public 1.hour
    @posts = BlogPost.published
  end

  def show
    @post = BlogPost.find_published!(params[:slug])
    cache_public 1.hour
  end
end

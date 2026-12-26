# frozen_string_literal: true

# One page of Discover's "everything" view: official posts and public spots,
# newest first. Reads only the ids and dates of the newest rows that can reach
# the page, then builds records for the page's PER_PAGE alone. (Discover used to
# build every public spot on each visit; the load test, script/load_test.rb,
# caught it at 10,000 spots.)
class DiscoverItems
  PER_PAGE = 20
  # Far past any real page; keeps a made-up ?page= inside what Postgres can count.
  MAX_PAGE = 1_000_000

  # posts / spots: scopes already narrowed to what the viewer may see.
  def initialize(posts:, spots:, page:)
    @posts = posts
    @spots = spots
    @page = page.to_i.clamp(1, MAX_PAGE)
  end

  # The total only reaches one row past this page: enough to know whether there
  # is a next one, without counting both tables on every visit.
  def page
    Kaminari.paginate_array(records, limit: PER_PAGE, offset: offset, total_count: newest_rows.size)
  end

  private

  def offset = (@page - 1) * PER_PAGE

  def records
    refs = newest_refs
    found = { 'Post' => posts_for(ids(refs, 'Post')), 'Spot' => spots_for(ids(refs, 'Spot')) }
    refs.filter_map { |type, id| found.fetch(type)[id] }
  end

  def newest_refs
    newest_rows.sort_by { |type, id, created_at| [created_at, id, type] }.reverse[offset, PER_PAGE] || []
  end

  def newest_rows
    @newest_rows ||= newest(@posts, 'Post') + newest(@spots, 'Spot')
  end

  def newest(scope, type)
    scope.order(created_at: :desc, id: :desc).limit(offset + PER_PAGE + 1).pluck(:id, :created_at)
         .map { |id, created_at| [type, id, created_at] }
  end

  def ids(refs, type) = refs.filter_map { |ref_type, id| id if ref_type == type }

  # The viewer's scope again, not the bare model: an item hidden between the two
  # queries drops out.
  def posts_for(ids)
    @posts.where(id: ids).includes(:likes, :recasts, user: { avatar_attachment: :blob })
          .with_attached_photo.index_by(&:id)
  end

  def spots_for(ids)
    @spots.where(id: ids).includes(:likes, :spot_shares, users: { avatar_attachment: :blob }).index_by(&:id)
  end
end

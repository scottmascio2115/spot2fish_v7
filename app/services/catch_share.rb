# frozen_string_literal: true

# A catch shown to anyone who holds its link (S2F-160). Every rule about who may
# open the link and what it may say lives here; CatchSharesController and its
# views add none.
#
# The link is a signed id with no expiry and no row of its own, so it can not be
# revoked by itself: the rules in open_to? are asked again on every request, and
# turning the catch private is the off switch.
class CatchShare
  PURPOSE = :catch_share
  ADULT_AGE = 18
  SECRET_SPOT = 'a secret spot'
  UNNAMED_ANGLER = 'A Spot2fish angler'
  # The one copy of the photo that is served. strip drops everything the camera
  # wrote in the file (EXIF, GPS, XMP); the picture is turned upright first.
  PHOTO_RENDITION = { format: :jpg, resize_to_limit: [1200, 1200], strip: true }.freeze

  # The paths of the page and of its photo (S2F-161), in every spelling the
  # routes accept: repeated slashes, a trailing one, a format suffix.
  LINK_PATH = %r{\A/+c/+([^/.]+)(?:/+photo)?(?:\.[^/]+)?/*\z}
  private_constant :LINK_PATH

  attr_reader :record

  def self.token_for(record)
    record.signed_id(purpose: PURPOSE)
  end

  # Is this address a share link, open or closed? Only the token's signature is
  # checked: no query, and no host, because the app answers on several.
  def self.link?(url)
    token = URI.parse(url.to_s).path.to_s[LINK_PATH, 1]
    return false unless token

    Catch.signed_id_verifier
         .verified(Rack::Utils.unescape_path(token), purpose: Catch.combine_signed_id_purposes(PURPOSE)).present?
  rescue URI::Error
    false
  end

  # Raises the same RecordNotFound for a bad token and for a closed link.
  def self.find!(token, viewer:)
    record = Catch.preload(:fish, :user).find_signed(token, purpose: PURPOSE)
    share = new(record) if record
    raise ActiveRecord::RecordNotFound unless share&.open_to?(viewer)

    share
  end

  def initialize(record)
    @record = record
  end

  # viewer is nil for a signed-out visitor.
  def open_to?(viewer)
    record.public? && !record.under_review? && angler_may_share? && !Block.between?(viewer, angler)
  end

  # Never User#name, which falls back to a name made from the email address.
  def angler_name
    angler.display_name.presence || UNNAMED_ANGLER
  end

  # The city and state of a publicly listed spot, the same for every viewer.
  # Not Spot#location_label: it falls back to the free-text location and address.
  def place
    @place ||= Array(Spot.publicly_listed.where(id: record.spot_id).pick(:city, :state))
               .compact_blank.join(', ').presence || SECRET_SPOT
  end

  # The photo, once screening found the current file safe; else nil. Stricter
  # than the feed, which shows a photo while it waits for its verdict. Also nil
  # for an old file of a type no JPEG can be made from.
  def photo
    attachment = record.photo
    return unless attachment.attached? && attachment.variable?

    attachment if PhotoScreening.exists?(blob_id: attachment.blob.id, status: 'safe')
  end

  # The bytes of PHOTO_RENDITION, or nil when there is no photo to show. Raises
  # ActiveStorage::FileNotFoundError when the original is gone from storage.
  def photo_jpeg
    rendition = photo&.variant(**PHOTO_RENDITION)&.processed
    stored = rendition&.image&.blob
    return if stored.nil?

    jpeg = download_or_restore(rendition, stored)
    jpeg if kept?(stored)
  end

  def species
    record.fish.name
  end

  def length
    measure(record.length, Catch::LENGTH_UNIT)
  end

  def weight
    measure(record.weight, Catch::WEIGHT_UNIT)
  end

  # The day only: the time of day is a hint about the angler's routine.
  def caught_on
    record.caught_at.strftime('%b %-d, %Y')
  end

  # "24 in walleye, caught by Dan"
  def title
    size = length || weight
    fish = size ? "#{size} #{species.downcase}" : species
    by = angler_name == UNNAMED_ANGLER ? UNNAMED_ANGLER.downcase_first : angler_name
    "#{fish}, caught by #{by}"
  end

  # "Caught in Duluth, Minnesota on Jun 3, 2026."
  def description
    "Caught #{place == SECRET_SPOT ? 'at' : 'in'} #{place} on #{caught_on}."
  end

  private

  # Active Storage saves a rendition's row before it uploads the file. A missing
  # file is therefore either lost or still on its way from another request, and
  # nothing tells which. So the row is never dropped: that would leave the late
  # file in storage with no row to remove it by. The same picture is stored again
  # under the same key, which is right in both cases and waits for nobody.
  def download_or_restore(rendition, stored)
    stored.download
  rescue ActiveStorage::FileNotFoundError
    jpeg = rendition.blob.open do |original|
      rendition.variation.transform(original) { |file| File.binread(file.path) }
    end
    stored.upload(StringIO.new(jpeg), identify: false)
    stored.save!
    jpeg
  end

  # Asked after any upload. If the catch was deleted meanwhile, its purge may have
  # run before the file arrived, so the file is removed here. A purge deletes the
  # row first and the file second: a row still there means the purge is yet to come.
  def kept?(stored)
    return true if ActiveStorage::Blob.exists?(stored.id)

    stored.delete
    false
  end

  def angler
    record.user
  end

  # The flag is asked about the angler, not the viewer: a signed-out visitor is
  # only "in" at `on`, so every link sent at an earlier stage would be a 404.
  # An angler with no birthdate may share (Scott, 2026-12-21).
  def angler_may_share?
    FeatureFlag.enabled?(:catch_share_link, angler) && !angler.smoke_test? && !minor? && !angler.posting_suspended?
  end

  def minor?
    age = angler.age
    age.present? && age < ADULT_AGE
  end

  def measure(value, unit)
    return if value.blank?

    "#{ActiveSupport::NumberHelper.number_to_rounded(value, precision: 2, strip_insignificant_zeros: true)} #{unit}"
  end
end

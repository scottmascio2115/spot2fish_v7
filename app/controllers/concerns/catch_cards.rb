# frozen_string_literal: true

# What the catch cards of CatchesController's answers show beyond the catch
# itself: the PB chip (S2F-150) and the Share button (S2F-162). The cards only
# read what is set here (CatchesHelper); pages that set nothing (the feed,
# profiles) show neither and run no query for them.
module CatchCards
  extend ActiveSupport::Concern

  private

  # The species the catch has and the one the form sends (nil when the flag is off).
  def track_personal_bests
    @personal_bests = PersonalBests::Change.start(current_user, @catch&.fish_id, params[:catch].try(:dig, :fish_id))
  end

  # The success notice, plus "New personal best ..." when the save made one.
  def with_personal_best(notice) = @personal_bests ? @personal_bests.notice(notice, @catch) : notice

  # Which of the catches a response renders get the Share button, and which of
  # those say the link shows their photo only after an automatic check.
  def offer_share(catches)
    @shareable_ids = CatchShare.shareable_ids(current_user, catches)
    shareable = catches.select { |record| @shareable_ids.include?(record.id) }
    @share_photo_pending_ids = CatchShare.photo_pending_ids(shareable)
  end

  # The answer to a create (a repeated one too, CatchFormFromPhone), update or
  # destroy. Its stream renders the catch (gone after a destroy) and the cards
  # whose PB status changed.
  def respond_with_saved_cards(notice)
    notice = with_personal_best(notice)
    offer_share([@catch, *@personal_bests&.changed_catches(except: @catch)])
    refresh_or_respond_with_success catches_path, notice
  end
end

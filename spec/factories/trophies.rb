# frozen_string_literal: true

FactoryBot.define do
  factory :trophy do
    association :fish
    category { :length }
    # A photo-less catch on the same species: the auto-awarder (which requires a
    # photo) won't pre-create a conflicting trophy, so this factory can stand the
    # Trophy row up explicitly. Trophy itself doesn't require the photo. The
    # catch is public because only public catches hold trophies, and a trophy on
    # a private catch is hidden from everyone but its owner.
    catch { association :catch, :public, fish: fish }
  end
end

# frozen_string_literal: true

# Public, keyword-targeted marketing pages (no auth): the "Fishing Spot Finder"
# landing page and an FAQ hub. FAQS is the single source of truth for both the
# visible accordion and the FAQPage JSON-LD, so schema and page text never drift
# (a mismatch is a Google rich-results penalty).
class MarketingController < BasePublicController
  FAQS = [
    {
      question: 'Where can I fish near me?',
      answer: 'Use the Spot2Fish fishing spot finder to browse public fishing spots — piers, ' \
              'lakes, beaches and shorelines — across the US. Open any spot to see its location ' \
              'and map, then create a free account to save your own spots near you.'
    },
    {
      question: 'How do I save fishing spots from Google Maps?',
      answer: 'Sign up for a free Spot2Fish account. When you find a spot on Google Maps, drop it ' \
              'into Spot2Fish and it is saved to your private logbook so you never lose it. You can ' \
              'group spots into trips and share them with your crew.'
    },
    {
      question: 'Is Spot2Fish free?',
      answer: 'Yes. Saving spots, logging catches, and asking Skipper — your A.I. fishing guide — ' \
              'are free. You get three free Skipper questions with no account needed.'
    },
    {
      question: 'What is Skipper?',
      answer: 'Skipper is Spot2Fish\'s A.I. fishing guide. Ask it where the fish are biting, what ' \
              'bait or lure to throw, and how to rig it, and get instant, tailored answers.'
    },
    {
      question: 'Are the fishing spots public and accurate?',
      answer: 'The directory lists verified public fishing spots such as public piers and shorelines. ' \
              'Exact coordinates of user-saved spots stay private — public spots show an approximate ' \
              'area so honey holes stay protected.'
    },
    {
      question: 'Do I need a fishing license?',
      answer: 'Most US states require a fishing license to fish, though many public piers let you ' \
              'fish license-free. Always check your state and local regulations before you head out.'
    }
  ].freeze

  SOLUNAR_FAQS = [
    {
      question: 'What is the best time of day to fish?',
      answer: 'Fish tend to feed most actively at dawn and dusk, and during the major and minor ' \
              'solunar periods tied to the moon overhead and underfoot. Overcast days can extend ' \
              'the bite through midday.'
    },
    {
      question: 'Does the moon phase affect fishing?',
      answer: 'Yes. Many anglers find fishing is strongest around the new moon and full moon, when ' \
              'tidal movement and feeding activity peak. The days on either side of those phases are ' \
              'often productive too.'
    },
    {
      question: 'What is a solunar calendar?',
      answer: 'A solunar calendar predicts periods of increased fish and wildlife activity based on ' \
              'the position of the sun and moon. Combine it with local weather, water temperature, ' \
              'and season for the best results.'
    }
  ].freeze

  def fishing_spot_finder
    @faqs = FAQS
    @top_states = Spot.publicly_listed.where.not(state: [nil, '']).distinct.pluck(:state).sort
    cache_listing(@top_states, @faqs)
  end

  def faq
    cache_public 6.hours
    @faqs = FAQS
  end

  def best_times_to_fish
    @winter_fish = Fish.where(name: WinterSpeciesNotes.names).ordered.to_a if winter_species_content?
    cache_public 3.hours unless winter_line_for_this_visitor_only?
    @faqs = SOLUNAR_FAQS
    @today = Date.current
    @outlook = (0..6).map { |offset| MoonPhase.for(@today + offset) }
  end

  private

  # The winter line (S2F-087) shown to a visitor anonymous visitors would not
  # see it for (an admin at the admins stage, a member at pct:25): that page is
  # one visitor's view, so leave Rails' default private caching in place.
  def winter_line_for_this_visitor_only?
    @winter_fish.present? && !FeatureFlag.enabled?(:winter_species_content, nil)
  end
end

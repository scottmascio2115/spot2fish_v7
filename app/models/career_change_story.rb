# frozen_string_literal: true

# The facts behind Scott's story at /blog/career-change: from trading to
# building Spot2Fish. The page itself is career_change/index.
module CareerChangeStory
  # A change in how Scott thought: two lines from the same week of his 2014
  # pages (CareerChangeEntry), word for word.
  Change = Data.define(:name, :slug, :before, :after)

  CHANGES = [
    Change.new(
      name: 'Asking questions', slug: 'week-2',
      before: 'it is difficult to admit weaknesses',
      after: 'just ask the question, and just like that you will go from not knowing to knowing.'
    ),
    Change.new(
      name: 'The scoreboard', slug: 'week-4',
      before: 'My goal everyday was to make as much money as possible and crush all other traders by any ' \
              'means necessary.',
      after: 'My goals now are to be better than I was the previous day at programming, improve the rate at which ' \
             'I learn new skills, and seek to help my fellow programmers in areas where they may struggle.'
    ),
    Change.new(
      name: 'Leaving', slug: 'week-5',
      before: 'I remember thinking I would move to Chicago, become a big time trader, live a wealthy lifestyle, ' \
              'marry, have kids, retire and live happily ever after.',
      after: 'The fact that I am eager to get to work and truly have been enjoying my apprenticeship has solidified ' \
             'that I made the correct decision to change careers.'
    )
  ].freeze

  # When each version of the app began: the first commit in its repository.
  VERSIONS = {
    'October 2013' => 'Mudfish, in Sinatra',
    'November 2014' => 'A Rails API with an Angular front end',
    'February 2015' => 'Node.js, with new spots showing up live',
    'April 2015' => 'An iPhone app in Swift, in the App Store that July',
    'May 2017' => 'A mobile app in Ionic',
    'December 2017' => 'Rails again, with paid subscriptions',
    'April 2023' => 'Rails once more, the version that’s live today'
  }.freeze
end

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
      before: 'My goal everyday was to make as much money as possible',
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

  Version = Data.define(:tool, :url, :text)

  # When each version of the app began: the first commit in its repository.
  VERSIONS = {
    'October 2013' => ['Sinatra', 'https://sinatrarb.com/',
                       ', a small tool for making websites in the Ruby language. This was Mudfish'],
    'November 2014' => ['Rails', 'https://rubyonrails.org/',
                        ', a bigger Ruby tool for the data, with a JavaScript one called Angular for the part you see'],
    'February 2015' => ['Node.js', 'https://nodejs.org/',
                        ', JavaScript on the server, with new spots showing up without a reload'],
    'April 2015' => ['Swift', 'https://www.swift.org/',
                     ', Apple’s language, for an iPhone app that was in the App Store that July'],
    'May 2017' => ['Ionic', 'https://ionicframework.com/', ', one app for both kinds of phone'],
    'December 2017' => ['Rails', nil, ' again, with paid subscriptions'],
    'April 2023' => ['Rails', nil, ' once more, the version that’s live today']
  }.transform_values { |tool, url, text| Version.new(tool:, url:, text:) }.freeze
end

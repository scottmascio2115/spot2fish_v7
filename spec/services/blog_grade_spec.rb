# frozen_string_literal: true

require 'rails_helper'

RSpec.describe BlogGrade do
  let(:post) do
    meta = { 'slug' => 'a-post', 'title' => 'A post', 'summary' => 'About it', 'date' => '2026-12-29' }
    BlogPost.new(path: 'a-post.md', meta:, body: "I broke it\non purpose, and nobody noticed.")
  end
  let(:rubric) do
    a, b, c = %w[a b c].map { |key| { 'key' => key, 'question' => "#{key}?" } }
    title = { 'key' => 'title', 'question' => 'Short?', 'measured' => true }
    [{ 'key' => 'one', 'name' => 'One', 'checks' => [a, b] },
     { 'key' => 'two', 'name' => 'Two', 'checks' => [c, title] }]
  end
  let(:yes) { { 'points' => 2, 'quote' => 'I broke it on purpose' } }
  let(:partly) { { 'points' => 1, 'quote' => 'nobody noticed', 'fix' => 'Say who.' } }
  let(:none) { { 'points' => 0, 'fix' => 'Add one.' } }

  def graded(digest: described_class.digest(post), **checks)
    described_class.new(post, rubric:, answers: { 'digest' => digest, 'checks' => checks })
  end

  it 'turns points into a score and a letter per category, and averages them' do
    result = graded('a' => yes, 'b' => partly, 'c' => none)

    expect(result).to be_graded
    expect(result.categories.map { |c| [c.name, c.score, c.letter, c.on_target?] })
      .to eq([['One', 75.0, 'C', false], ['Two', 50.0, 'F', false]])
    expect(result.score).to eq(62.5)
    expect(result.letter).to eq('D')
    expect(result).not_to be_on_target
  end

  it 'lists only the checks that lost points, with how to win them back' do
    one, two = graded('a' => yes, 'b' => partly, 'c' => none).categories

    expect(one.to_improve.map { |check| [check.key, check.fix] }).to eq([['b', 'Say who.']])
    expect(two.to_improve.map(&:key)).to eq(['c'])
    expect(two.checks.last).to have_attributes(measured: true, points: 2, fix: nil)
  end

  it 'gives each letter from its lowest score up' do
    scores = { 100 => 'A+', 99.99 => 'A', 90 => 'A', 89.99 => 'B', 80 => 'B',
               79.99 => 'C', 70 => 'C', 69.99 => 'D', 60 => 'D', 59.99 => 'F', 0 => 'F' }

    expect(scores.keys.index_with { |score| described_class.letter(score) }).to eq(scores)
  end

  it "wants a B in a category and an A overall, Scott's goal" do
    all_yes = graded('a' => yes, 'b' => yes, 'c' => yes)

    expect(all_yes).to be_on_target
    expect(described_class::CATEGORY_GOAL).to eq(80)
    expect(described_class::OVERALL_GOAL).to eq(90)
  end

  it 'is not graded once the text has changed, without an answer, or when a question is missing' do
    answers = { 'a' => yes, 'b' => yes, 'c' => yes }

    expect(graded(**answers, digest: 'older')).not_to be_graded
    expect(graded(**answers, digest: 'older').problems).to be_empty
    expect(described_class.new(post, rubric:, answers: nil)).not_to be_graded
    expect(graded(**answers.except('c'))).not_to be_graded
    expect(graded(**answers.except('c')).problems).to eq(['c: not answered'])
  end

  it 'has a digest that follows the title, summary and text but not the date or whether it is out' do
    copy = lambda do |changes, body = post.body|
      meta = { 'slug' => 'a-post', 'title' => 'A post', 'summary' => 'About it', 'date' => '2027-01-05' }
      described_class.digest(BlogPost.new(path: 'b.md', meta: meta.merge(changes), body:))
    end

    expect(copy.call('published' => true)).to eq(described_class.digest(post))
    expect([copy.call('title' => 'B'), copy.call('summary' => 'B'), copy.call({}, 'B')])
      .to all(satisfy { |digest| digest != described_class.digest(post) })
  end

  it 'refuses a point with no words from the post behind it, and a lost point with no fix' do
    problems = graded('a' => yes.merge('quote' => 'I fixed it'), 'b' => partly.except('fix'), 'c' => { 'points' => 3 },
                      'title' => yes).problems

    expect(problems).to contain_exactly('a: needs a quote from the post', 'b: needs a fix',
                                        'c: points must be 0, 1 or 2', 'title: not a question to answer')
  end

  describe 'the first impression' do
    let(:rubric) do
      [{ 'key' => 'first_impression', 'name' => 'First', 'checks' => [{ 'key' => 'a', 'question' => 'a?' }] },
       { 'key' => 'one', 'name' => 'One', 'checks' => [{ 'key' => 'b', 'question' => 'b?' }] }]
    end
    let(:summary) { { 'points' => 2, 'quote' => 'About it' } }

    it 'takes its words from the title or summary, not from the text' do
      expect(graded('a' => summary, 'b' => yes).problems).to eq([])
      expect(graded('a' => yes, 'b' => yes).problems).to eq(['a: needs a quote from the post'])
    end

    it 'needs every point, where another category needs a B' do
      weak = graded('a' => summary.merge('points' => 1, 'fix' => 'Say what.'), 'b' => yes)

      expect(graded('a' => summary, 'b' => yes).first_impression).to have_attributes(letter: 'A+', on_target?: true)
      expect(weak.first_impression).not_to be_on_target
    end
  end

  it 'is out of date once a picture changes, because pictures hold words' do
    Dir.mktmpdir do |dir|
      allow(Rails).to receive(:public_path).and_return(Pathname(dir))
      FileUtils.mkdir_p(File.join(dir, 'blog/x'))
      shown = BlogPost.new(path: 'b.md', meta: { 'slug' => 'b', 'date' => '2027-01-05' }, body: '![Alt](/blog/x/1.jpg)')
      missing = described_class.digest(shown)
      digests = %w[one two].map do |bytes|
        File.write(File.join(dir, 'blog/x/1.jpg'), bytes)
        described_class.digest(shown)
      end
      expect([missing, *digests].uniq.size).to eq(3)
    end
  end

  it 'reads the files on every call in development, and once per release in production' do
    allow(described_class).to receive(:answers).and_call_original
    2.times { described_class.for_all_posts }
    expect(described_class).to have_received(:answers).twice

    allow(Rails.env).to receive(:production?).and_return(true)
    first = described_class.for_all_posts
    expect(described_class.for_all_posts).to equal(first)
    expect(described_class).to have_received(:answers).exactly(3).times
  ensure
    described_class.instance_variable_set(:@for_all_posts, nil)
    BlogPost.instance_variable_set(:@all, nil)
  end

  describe 'the real rubric and answers' do
    let(:rubric) { described_class.rubric }

    it "covers Scott's six categories, and marks the ones he didn't ask for" do
      asked, extra = rubric.partition { |category| !category['extra'] }

      expect(asked.pluck('name')).to eq(%w[Teaching Storytelling Writing Professionalism Hireability Impress])
      expect(extra.pluck('name')).to eq(['First impression', 'Proof', 'Easy to read'])
    end

    it 'has five questions in each category and one more in Writing, each with its own key' do
      checks = rubric.flat_map { |category| category['checks'] }

      expect(rubric.to_h { |category| [category['key'], category['checks'].size] }.reject { |_, size| size == 5 })
        .to eq('writing' => 6)
      expect(rubric.find { |category| category['key'] == 'writing' }['checks'].pluck('key')).to include('every_word')
      expect(checks.pluck('key').uniq.size).to eq(checks.size)
      expect(checks.select { |check| check['measured'] }.pluck('key').map(&:to_sym))
        .to match_array(BlogGradeMeasures.public_instance_methods(false))
    end

    # A post whose text changed since is only "not graded" on /admin, so
    # editing or publishing a post never waits for its grade.
    it 'traces every answer about the current text to the post' do
      problems = described_class.for_all_posts.to_h { |graded| [graded.post.slug, graded.problems] }

      expect(problems.values.flatten).to be_empty, problems.inspect
      expect(described_class.for_all_posts.map { |graded| graded.post.slug }).to eq(BlogPost.all.map(&:slug))
    end
  end
end

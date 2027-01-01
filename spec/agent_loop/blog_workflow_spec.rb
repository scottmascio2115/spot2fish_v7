# frozen_string_literal: true

require 'yaml'

# Scott's blog workflow (2026-12-26): get an idea or take his, confirm it's
# worth a post, write it, have the adversarial agent review it, give him the
# blog post and the LinkedIn post. Mondays and Thursdays, for Tuesday and
# Friday. Nothing is published without his review.
RSpec.describe 'The blog workflow' do
  root = File.expand_path('../..', __dir__)
  read = ->(path) { File.read(File.join(root, path)) }
  meta = ->(path) { YAML.safe_load(read.call(path)[/\A---\n(.*?)\n---/m, 1]) }

  let(:skill) { read.call('.claude/skills/blog-post/SKILL.md') }
  let(:announcer) { read.call('.claude/agents/announcer.md') }
  let(:critic) { read.call('.claude/agents/blog-critic.md') }
  let(:ideator) { read.call('.claude/agents/blog-ideator.md') }
  let(:judge) { read.call('.claude/agents/blog-judge.md') }

  describe 'the order of the steps' do
    it 'is idea, worth it, write, review, grade, LinkedIn, last read, Scott, publish' do
      headings = skill.scan(/^## \d\. (.+)$/).flatten

      expect(headings).to eq(['Get an idea', 'Confirm it is worth a post', 'Write the blog post',
                              'Adversarial review', 'Grade it until it averages an A', 'Write the LinkedIn post',
                              'One last read-through', 'Give Scott both drafts', 'Publish, only on his yes'])
    end

    it 'spawns the right agent in each step' do
      steps = skill.split(/^## (?=\d\. )/).drop(1)

      expect(steps[0]).to include('`blog-ideator`', '`app`', '`industry`')
      expect(steps[1]).to include('`blog-judge`')
      expect(steps[2]).to include('`announcer`', 'What the reader learns', 'spec/blog/examples_spec.rb')
      expect(steps[3]).to include('`blog-critic`', 'only the path', 'two rounds', '`blog-ux-reviewer`')
      expect(steps[4]).to include('blog:ready', '`announcer`', '`blog-critic`')
      expect(steps[5]).to include('`announcer`', '`blog-critic`', 'both drafts')
    end
  end

  describe 'ideas' do
    it 'come from the app and how it is built, or from software engineering and agentic workflows' do
      expect(ideator).to include('`app`', '`industry`', 'software engineering', 'agentic AI workflows')
      expect(ideator).to include('work/blog_ideas.md', 'docs/untrusted_input.md')
    end

    it 'can come from Scott in plain words, and his go first' do
      description = meta.call('.claude/skills/blog-post/SKILL.md')

      expect(description['description']).to include('Use only when Scott himself gives a topic', 'scheduled')
      expect(description).not_to have_key('disable-model-invocation')
      expect(read.call('work/decisions.md')).to include('"I just give you a topic and you write the blog post')
      expect(skill).to include("Scott's topic comes first")
    end

    it 'wait behind posts that are finished and not published yet' do
      expect(skill).to include('`published: false`', 'lowest `position`')
    end
  end

  describe 'the judge' do
    it 'can say no, and only reads' do
      expect(meta.call('.claude/agents/blog-judge.md')['tools'].split(', ')).to contain_exactly('Read', 'Grep', 'Glob',
                                                                                                'Bash')
      expect(judge).to include('VERDICT: write it | not worth it', 'After reading this, you can', 'You change nothing')
      expect(skill).to include('nothing gets written')
    end

    it 'never overrules a topic Scott gave' do
      expect(judge).to include('A topic from Scott is always written')
    end
  end

  describe 'nothing is published without Scott' do
    it 'needs a separate yes from him for the blog post and for LinkedIn' do
      expect(skill).to include('Never publish either one', 'Merging the blog PR is his', 'his own "post it"',
                               'answers 200', 'Silence is not a yes')
    end

    it 'keeps every agent that writes or reads a post from publishing it' do
      expect([announcer, ideator].map { |text| text[/^description:.*$/] }).to all(include('Never posts'))
    end
  end

  it 'never describes something that does not exist' do
    expect(skill).to include("Never write about something we don't have")
    expect(skill).to include('reviewed by the `reviewer` and tested by `qa`', 'Scott merges it')
  end

  # Scott, 2026-12-27: "when a blog post is done, run a check to see if it
  # belongs in a learning path".
  it 'checks every finished post for a learning path, and tells Scott the answer' do
    review = skill[/^## 4\. .*?(?=^## 5\. )/m]
    expect(review).to include('Learning path check', 'on every post once its text is settled', 'one path at most',
                              'Next step of a path', 'Start of a new path', 'No path')
    expect(review.index('Learning path check')).to be < review.index('`blog-ux-reviewer`')
    expect(skill[/^## 8\. .*?(?=^## 9\. )/m]).to include('which learning path it joins and why (or why none)')
  end

  # Scott, 2026-12-27: run the UX reviewer on each blog post.
  it 'has the page checked on a phone and a desktop, on the running app' do
    reviewer = read.call('.claude/agents/blog-ux-reviewer.md')
    expect(reviewer).to include('390x844', '1280x800', 'VERDICT: pass | send back', 'Never review on production')
    expect(announcer).to include('one path at most')
  end

  # Scott, 2026-12-29: "make judging part of the creation workflow process and
  # don't submit the draft for review until it averages an A".
  it 'keeps a draft from Scott until it averages an A, however many rounds that takes' do
    grading = skill[/^## 5\. .*?(?=^## 6\. )/m]
    expect(grading).to include('blog:questions', 'blog:ready', 'only when the overall grade is an A', 'start over at 1',
                               "Don't send the draft", 'a B or better in every category')
    handover = skill[/^## 8\. .*?(?=^## 9\. )/m]
    expect(handover).to include('the last read-through passed', '`bin/rails "blog:ready[<slug>]"` passes',
                                'its overall grade and any category below a B')
  end

  # Scott, 2026-12-29: "the final step in each blog post creation should be one
  # last adversarial read through to ensure everything flows".
  it 'ends with a fresh adversarial read of the finished post, and nothing changes after it' do
    last_read = skill[/^## 7\. .*?(?=^## 8\. )/m]
    expect(last_read).to include('fresh `blog-critic`', 'only the path', 'whether the post flows',
                                 'Nothing in the post changes after this read')
    expect(last_read).to include('the grade in step 5 again, and then this read again', "Don't send the draft")
  end

  # Scott, 2026-12-31: a summary rewritten after its review reached him unread.
  it 'judges the summary in the last read, and reviews the page again when the summary changes' do
    last_read = skill[/^## 7\. .*?(?=^## 8\. )/m]
    expect(last_read).to include('the title and summary first')
    expect(skill).to include('**When the summary changes** after any review',
                             '`blog-ux-reviewer` looks at the page again')
    expect(announcer).to include('The summary is the first thing a reader sees')
    expect(skill).to include('opens every picture to read the words in it', 'Its `FIRST LINES:` has to say A+')
  end

  # Scott, 2026-12-31, about a summary that every review had passed: "does
  # 'barely changed what they found' make sense? who and what did they find?"
  it 'has a reader who never saw the post check the title and summary' do
    questions = read.call('.claude/skills/blog-post/cold-read.md')
    expect(questions).to include('WHO:', 'WHAT:', 'RESULT:', 'SURE OF:', 'COLD READ: not clear',
                                 "a result that's never named are never EXTRA")
    expect(skill).to include('**Cold read of the title and summary**', 'prints and nothing else',
                             'a new cold read, a fresh `blog-critic`')
    expect(critic).to include('For every result', 'a blank is a no', 'barely changed what they found')
  end

  it 'never lets a post earn its grade by moving the bar' do
    expect(skill).to include('Never raise a point without a change to the post', "a result that isn't true",
                             'never change the rubric to pass a post', 'never the earlier grades')
  end

  it 'has the critic read the LinkedIn post too' do
    expect(critic).to include('LINKEDIN:')
  end

  it 'opens every LinkedIn post with its topic' do
    expect([announcer, skill]).to all(include('"On load testing"'))
    expect(critic).to include('after the topic line')
  end

  it 'runs on Mondays and Thursdays, for two LinkedIn posts a week' do
    expect(skill).to include('Mondays and Thursdays', 'Tuesday', 'Friday')
    expect(YAML.load_file(File.join(root, 'work/announcements/settings.yml'),
                          permitted_classes: [Date])['posts_per_week']).to eq(2)
  end

  it 'is the only blog workflow' do
    expect(Dir.exist?(File.join(root, '.claude/skills/linkedin-weekly'))).to be(false)
    expect([announcer, critic, ideator, judge].map { |text| text[/^description:.*$/] }).to all(include('blog-post'))
    expect(read.call('CLAUDE.md')).to include('`blog-post`', '`blog-ideator`', '`blog-judge`')
  end
end

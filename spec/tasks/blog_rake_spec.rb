# frozen_string_literal: true

require 'rails_helper'
require 'rake'

RSpec.describe 'blog rake tasks' do
  before(:all) do
    Rails.application.load_tasks if Rake::Task.tasks.empty?
  end

  let(:post) { BlogPost.all.find { |candidate| candidate.slug == 'roll-back-first-debug-second' } }

  def output_of(name, *)
    Rake::Task[name].reenable
    original = $stdout
    $stdout = StringIO.new
    Rake::Task[name].invoke(*)
    $stdout.string
  ensure
    $stdout = original
  end

  it 'prints each post with its grades, or that it has none' do
    allow(BlogGrade).to receive(:answers).and_return(BlogGrade.answers.slice(post.slug))

    output = output_of('blog:grades')

    expect(output).to match(/^[A-F]\+? \d+  roll-back-first-debug-second$/)
    expect(output).to match(/^  First impression [A-F]\+? \(\d+\), Teaching [A-F]\+? \(\d+\)/)
    expect(output).to include('Not graded  how-i-built-my-ai-agent-workflow')
  end

  it 'prints the questions a reader answers, as YAML to fill in' do
    output = output_of('blog:questions', post.slug)
    entry = YAML.safe_load(output.gsub('points: ,', 'points: 2,'), permitted_classes: [Date]).fetch(post.slug)

    expect(entry['digest']).to eq(BlogGrade.digest(post))
    expect(entry['checks'].keys).to eq(BlogGrade.new(post, answers: nil).unanswered)
    expect(output).to include('# Teaching: Can a reader name')
  end

  it 'stops on a post that does not exist' do
    expect { output_of('blog:questions', 'nope') }.to raise_error(SystemExit).and output(/No blog post nope/).to_stderr
  end

  it 'prints a cold read with the title and summary, and nothing that leads to the post' do
    output = output_of('blog:cold', post.slug)

    expect(output).to include('COLD READ: clear', "TITLE: #{post.title}", "SUMMARY: #{post.summary}")
    expect(output).not_to include(post.slug, 'content/blog', post.body.lines.first.strip)
  end

  it 'prints a cold read of each summary that once confused Scott, and keeps what a reader must catch' do
    YAML.load_file(Rails.root.join('content/blog/cold_reads.yml'), permitted_classes: [Date]).each do |key, example|
      output = output_of('blog:cold', key)
      expect(output).to include("SUMMARY: #{example.fetch('summary')}")
      expect(output).not_to include('Scott')
      expect(example.fetch('summary')).to include(example.fetch('caught'))
    end
    expect { output_of('blog:cold', 'nope') }.to raise_error(SystemExit).and output(/No blog post nope/).to_stderr
  end

  # Scott, 2026-12-29: "don't submit the draft for review until it averages an A".
  describe 'blog:ready' do
    def with_points(points, first_points: points)
      checks = BlogGrade.new(post, answers: nil).unanswered.index_with do |key|
        first = key.start_with?('first_')
        { 'points' => first ? first_points : points, 'quote' => first ? post.title : 'The release was tiny',
          'fix' => 'Say more.' }
      end
      allow(BlogGrade).to receive(:answers)
        .and_return(post.slug => { 'digest' => BlogGrade.digest(post), 'checks' => checks })
    end

    it 'passes a post that averages an A' do
      with_points(2)

      expect(output_of('blog:ready', post.slug)).to match(/\AA\+? \d+ overall$/)
    end

    it 'fails one that does not, and says what holds it back' do
      with_points(1)

      expect { output_of('blog:ready', post.slug) }
        .to raise_error(SystemExit).and output(/has to average an A/).to_stderr
    end

    it 'fails one whose title and summary are short of an A+, whatever it averages' do
      with_points(2, first_points: 1)

      expect { output_of('blog:ready', post.slug) }
        .to raise_error(SystemExit).and output(/title and summary need an A\+/).to_stderr
    end

    it 'fails one with no grade for its text, with a point nobody can trace, or that does not exist' do
      allow(BlogGrade).to receive(:answers).and_return({})
      expect { output_of('blog:ready', post.slug) }.to raise_error(SystemExit).and output(/Not graded/).to_stderr

      with_points(3)
      expect { output_of('blog:ready', post.slug) }
        .to raise_error(SystemExit).and output(/first_clear: points must be/).to_stderr
      expect { output_of('blog:ready', 'nope') }.to raise_error(SystemExit).and output(/No blog post nope/).to_stderr
    end
  end
end

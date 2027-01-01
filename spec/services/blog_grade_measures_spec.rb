# frozen_string_literal: true

require 'rails_helper'

RSpec.describe BlogGradeMeasures do
  def measures(body = 'Text.', title: 'A post', date: '2026-12-29')
    meta = { 'slug' => 'a-post', 'title' => title, 'summary' => 'S', 'date' => date, 'tags' => ['tdd'] }
    described_class.new(BlogPost.new(path: 'a-post.md', meta:, body:))
  end

  def points(name, *, **) = measures(*, **).public_send(name).first

  def words(count) = (['word'] * count).join(' ')

  it 'wants both code and numbered steps to try' do
    code = "```\nrun it\n```"

    expect(points(:try_it, "#{code}\n\n1. Run it")).to eq(2)
    expect(measures(code).try_it).to eq([1, 'Add numbered steps to follow.'])
    expect(measures.try_it).to eq([0, 'Add a code example to copy and numbered steps to follow.'])
  end

  it 'compares the voice with the approved posts, and counts stock AI phrases against it' do
    approved = Rails.root.join('content/blog/2026-12-19-roll-back-first-debug-second.md').read.sub(/\A---.*?^---$/m, '')

    expect(points(:voice, approved)).to eq(2)
    expect(measures("#{approved}\n\nThis is a robust fix.").voice).to match([1, /stock AI word: robust/])
    expect(points(:voice, 'It is not what one would expect! ' * 40)).to eq(0)
  end

  it 'counts long paragraphs against the voice from 2027 on' do
    approved = Rails.root.join('content/blog/2026-12-19-roll-back-first-debug-second.md').read.sub(/\A---.*?^---$/m, '')

    expect(measures(approved, date: '2027-01-08').voice).to match([1, /long paragraphs/])
  end

  it 'scores plain words over long ones' do
    expect(points(:plain, 'The app was slow. I found out why and made it fast.')).to eq(2)
    expect(points(:plain, 'Organizational considerations necessitate infrastructural transformation.')).to eq(0)
  end

  it 'is finished only when the post has no problems' do
    sections = BlogPost::SECTIONS.map { |name| "## #{name}\n\nText." }.join("\n\n")

    expect(points(:finished, "#{sections}\n\n1. Try it")).to eq(2)
    expect(measures(sections).finished).to match([0, /nothing to try/])
  end

  it 'counts real numbers per 100 words' do
    expect(points(:numbers, "#{words(97)} 5 and 6 and 7.")).to eq(2)
    expect(points(:numbers, "#{words(99)} 5.")).to eq(1)
    expect(points(:numbers, words(100))).to eq(0)
  end

  it 'counts minutes, 8 or less' do
    expect([1600, 2000, 2001].map { |count| points(:length, words(count)) }).to eq([2, 1, 0])
  end

  it 'finds the longest paragraph, and takes each step of a list on its own' do
    expect([100, 140, 141].map { |count| points(:paragraphs, "Short one.\n\n#{words(count)}") }).to eq([2, 1, 0])
    expect(points(:paragraphs, "1. #{words(90)}\n2. #{words(90)}\n- #{words(90)}")).to eq(2)
  end

  it 'measures the title' do
    expect([70, 90, 91].map { |size| points(:title, title: 'a' * size) }).to eq([2, 1, 0])
  end

  it 'counts pictures' do
    image = '![Alt](/blog/a-post/a.jpg)'

    expect(['None', image, "#{image}\n\n#{image}\n\n#{image}"].map { |body| points(:pictures, body) }).to eq([0, 1, 2])
  end

  it 'measures the widest code line, and only in code' do
    code = ->(size) { "#{'a' * 200}\n\n```\n#{'a' * size}\n```" }

    expect([48, 70, 71].map { |size| points(:code_width, code.call(size)) }).to eq([2, 1, 0])
    expect(points(:code_width, 'a' * 200)).to eq(2)
  end
end

# frozen_string_literal: true

namespace :blog do
  desc 'Print the A to F grades of every blog post, and what is wrong with the answers'
  task grades: :environment do
    BlogGrade.for_all_posts.each do |grade|
      unless grade.graded?
        puts "Not graded  #{grade.post.slug}", *grade.problems.map { |problem| "  - #{problem}" }
        next
      end
      puts format('%<letter>s %<score>d  %<slug>s', letter: grade.letter, score: grade.score, slug: grade.post.slug)
      puts "  #{grade.categories.map { |c| "#{c.name} #{c.letter} (#{c.score.floor})" }.join(', ')}"
      puts(grade.problems.map { |problem| "  - #{problem}" })
    end
  end

  desc 'Print the questions to answer in content/blog/grades.yml for one post: rake "blog:questions[slug]"'
  task :questions, [:slug] => :environment do |_, args|
    post = BlogPost.all.find { |candidate| candidate.slug == args[:slug] } or abort "No blog post #{args[:slug]}"
    puts "#{post.slug}:", "  digest: #{BlogGrade.digest(post)}", "  graded_on: #{Date.current}", '  checks:'
    BlogGrade.rubric.each do |category|
      category['checks'].reject { |check| check['measured'] }.each do |check|
        puts "    # #{category['name']}: #{check['question']}",
             "    #{check['key']}: {points: , quote: \"\", fix: \"\"}"
      end
    end
  end

  # The gate in the blog-post skill (Scott, 2026-12-29): no draft goes to him
  # before it averages an A.
  desc 'Fail unless a post is graded and averages an A: rake "blog:ready[slug]"'
  task :ready, [:slug] => :environment do |_, args|
    grade = BlogGrade.for_all_posts.find { |candidate| candidate.post.slug == args[:slug] } or
      abort "No blog post #{args[:slug]}"
    abort ['Answers need fixing:', *grade.problems].join("\n  - ") if grade.problems.any?
    abort 'Not graded: the text is new or has changed since it was graded' unless grade.graded?

    puts "#{grade.letter} #{grade.score.floor} overall"
    grade.categories.reject(&:on_target?).each do |category|
      puts "  #{category.name} #{category.letter}", *category.to_improve.map { |check| "    - #{check.fix}" }
    end
    abort 'Not ready for Scott: it has to average an A' unless grade.on_target?
    abort 'Not ready for Scott: the title and summary need an A+' unless grade.first_impression.on_target?
  end
end

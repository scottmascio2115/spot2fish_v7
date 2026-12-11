# frozen_string_literal: true

module AgentLoop
  # A parsed `git diff -U0` between two refs: which files changed, how, and
  # the exact lines added (with their new line numbers) and removed. Shared by
  # the risk scorer and the migration guard so both read a change the same way.
  class Diff
    FileChange = Struct.new(:path, :old_path, :status, :added, :removed, keyword_init: true) do
      # added: { new_line_number => text }, removed: [text]
      def lines_changed = added.size + removed.size
      def added_text = added.values.join("\n")
      def removed_text = removed.join("\n")
      def deleted? = status == :deleted
      def new_file? = status == :added
    end

    attr_reader :files

    def self.from_git(base:, head:, repo: Dir.pwd)
      args = ['git', '-C', repo, 'diff', '-U0', '--no-color', '--no-ext-diff', '--find-renames', "#{base}...#{head}"]
      out = IO.popen(args, &:read)
      raise "git diff #{base}...#{head} failed" unless Process.last_status.success?

      new(out.force_encoding(Encoding::UTF_8).scrub)
    end

    def initialize(text)
      @files = []
      parse(text.to_s.dup.force_encoding(Encoding::UTF_8).scrub)
    end

    def [](path) = files.find { |f| f.path == path }
    def paths = files.map(&:path)
    def lines_changed = files.sum(&:lines_changed)
    def select(&) = files.select(&)

    private

    def parse(text)
      current = nil
      in_hunk = false
      line_no = nil

      text.each_line(chomp: true) do |line|
        if (m = line.match(%r{\Adiff --git a/(.+) b/(.+)\z}))
          current = FileChange.new(path: m[2], old_path: m[1], status: :modified, added: {}, removed: [])
          @files << current
          in_hunk = false
        elsif current.nil?
          next
        elsif !in_hunk
          parse_header(current, line) { |n| (line_no = n) && (in_hunk = true) }
        elsif (m = line.match(/\A@@ -\d+(?:,\d+)? \+(\d+)(?:,\d+)? @@/))
          line_no = m[1].to_i
        elsif line.start_with?('+')
          current.added[line_no] = line[1..]
          line_no += 1
        elsif line.start_with?('-')
          current.removed << line[1..]
        end
      end
    end

    def parse_header(current, line)
      case line
      when /\Anew file mode/ then current.status = :added
      when /\Adeleted file mode/ then current.status = :deleted
      when /\Arename from / then current.status = :renamed
      when /\A@@ -\d+(?:,\d+)? \+(\d+)(?:,\d+)? @@/ then yield Regexp.last_match(1).to_i
      end
    end
  end
end

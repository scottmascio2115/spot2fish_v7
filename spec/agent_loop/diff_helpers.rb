# frozen_string_literal: true

require_relative '../../script/agent_loop/diff'

# Builds `git diff -U0` text for specs without a git repo.
module DiffHelpers
  # files: { path => { added: { line => text } | [text], removed: [text], status: :added|:modified|:deleted } }
  def build_diff(files)
    text = files.map do |path, spec|
      added = spec[:added].is_a?(Array) ? spec[:added].each.with_index(1).to_h { |t, i| [i, t] } : (spec[:added] || {})
      removed = spec[:removed] || []
      header = "diff --git a/#{path} b/#{path}\n"
      header << "new file mode 100644\n" if spec[:status] == :added
      header << "deleted file mode 100644\n" if spec[:status] == :deleted
      header << "--- #{spec[:status] == :added ? File::NULL : "a/#{path}"}\n+++ b/#{path}\n"
      hunks = removed.map { |t| "@@ -1 +0,0 @@\n-#{t}\n" }.join
      added.each { |line, t| hunks << "@@ -0,0 +#{line} @@\n+#{t}\n" }
      header + hunks
    end.join
    AgentLoop::Diff.new(text)
  end
end

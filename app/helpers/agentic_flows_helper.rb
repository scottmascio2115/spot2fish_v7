# frozen_string_literal: true

# Helpers for the public /agentic-flow page.
module AgenticFlowsHelper
  REPO_URL = 'https://github.com/scottmascio2115/spot2fish_v7'
  LINKEDIN_URL = 'https://www.linkedin.com/in/scottmascio/'

  # A link target in the public repository, e.g. af_repo_url('blob/main/docs/ci.md').
  def af_repo_url(path = nil)
    [REPO_URL, path].compact.join('/')
  end

  # Inline <code> for a repo path or command, linked to the file when it is one.
  def af_code(text, path: nil)
    code = tag.code(text)
    path ? link_to(code, af_repo_url("blob/main/#{path}"), class: 'af-code-link') : code
  end
end

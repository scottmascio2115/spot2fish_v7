# frozen_string_literal: true

# The icon font (Material Symbols Outlined) is self-hosted as a SUBSET: only the
# icons listed in app/assets/fonts/material-symbols-icons.txt are in the file
# the app serves. An icon that is used but not listed renders as its ligature
# name in plain text ("add_circle"), so:
#
#   * `MaterialSymbols.used` scans the source for every icon name the app can
#     render, and spec/lib/material_symbols_spec.rb fails when one of them is
#     missing from the list;
#   * `rake fonts:material_symbols` rebuilds the font file from the list
#     (developer machine only, see lib/tasks/fonts.rake).
#
# Adding an icon: use it in a view, run `rake fonts:material_symbols`, commit
# the updated list and font.
module MaterialSymbols
  LIST = Rails.root.join('app/assets/fonts/material-symbols-icons.txt')
  FONT = Rails.root.join('app/assets/fonts/material-symbols-outlined.woff2')

  NAME = '[a-z][a-z0-9_]*'

  # Where a literal icon name can appear, per file type. Each pattern captures
  # the name.
  PATTERNS = {
    '{erb,rb}' => [
      /m3_icon\(\s*['"](#{NAME})['"]/,
      /\bicon:\s*['"](#{NAME})['"]/,
      %r{<md-icon[^>]*>\s*(#{NAME})\s*</md-icon>}m,
      /class="[^"]*material-symbols-outlined[^"]*"[^>]*>\s*(#{NAME})\s*</m,
      # [value, Label, icon] rows of the segmented filters (the label is capitalised).
      /%w\[\S+ [A-Z]\S* (#{NAME})\]/,
      /\[\s*'[^']*',\s*'[A-Z][^']*',\s*'(#{NAME})'\s*\]/
    ],
    'scss' => [/content:\s*['"](#{NAME})['"]/],
    'js' => [/["'](#{NAME}_mode)["']/]
  }.freeze

  ROOTS = %w[app/views app/helpers app/controllers app/models app/services app/javascript/controllers
             app/assets/stylesheets config/tours].freeze

  module_function

  # Icon names in the committed subset, sorted.
  def listed
    LIST.readlines(chomp: true).reject { |line| line.empty? || line.start_with?('#') }.sort
  end

  # Icon names found in the source, sorted.
  def used
    PATTERNS.flat_map do |extensions, patterns|
      Dir.glob(ROOTS.map { |root| Rails.root.join(root, "**/*.#{extensions}").to_s }).flat_map do |file|
        source = File.read(file)
        patterns.flat_map { |pattern| source.scan(pattern).flatten }
      end
    end.uniq.sort
  end
end

# frozen_string_literal: true

require 'net/http'

# Developer-machine task: rebuilds the self-hosted icon font from the icons the
# source uses (MaterialSymbols.used). The app never calls Google Fonts at
# runtime; this is the one place the upstream service is asked for a file, and
# the result is committed.
namespace :fonts do
  desc 'Rebuild the Material Symbols subset (app/assets/fonts) from the icons in use'
  task material_symbols: :environment do
    icons = MaterialSymbols.used
    # Axes: optical size follows font-size (20-48), FILL toggles 0-1; weight and
    # grade are fixed at the values the app renders (see base/_fonts.scss).
    stylesheet = URI('https://fonts.googleapis.com/css2?family=Material+Symbols+Outlined:' \
                     "opsz,wght,FILL,GRAD@20..48,400,0..1,0&icon_names=#{icons.join(',')}&display=block")
    # A current-browser user agent makes the service answer with WOFF2.
    agent = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 ' \
            '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36'
    css = Net::HTTP.get(stylesheet, 'User-Agent' => agent)
    font_url = css[/url\((https:[^)]+\.woff2)\)/, 1] or abort("No WOFF2 in the answer:\n#{css}")

    MaterialSymbols::FONT.binwrite(Net::HTTP.get(URI(font_url)))
    MaterialSymbols::LIST.write("#{icons.join("\n")}\n")
    puts "#{icons.size} icons, #{MaterialSymbols::FONT.size} bytes: #{MaterialSymbols::FONT.relative_path_from(Rails.root)}"
  end
end

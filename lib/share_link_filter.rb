# frozen_string_literal: true

# Takes a shared catch token out of text before it leaves the app: in every JSON
# log line (lib/structured_log.rb) and in what Sentry gets
# (config/initializers/sentry.rb). Whoever holds /c/<token> can open that catch.
#
# The token has the shape CatchShare.token_for writes. Plain Ruby, because the
# log needs it before the app is loaded, and no lookup: two substitutions per
# string.
#
# Nothing here raises, and text that can't be checked (UTF-16, for one) comes
# back as the mark, never as it was.
module ShareLinkFilter
  # Everything after /c/ is filtered, wherever an address can be, exception
  # messages included; the action name still tells the page from its photo.
  SHARE_LINK = %r{((?:/|%2f)c(?:/|%2f)+)[^?#\s]+}i
  # The token opens the catch whatever stands in front of it, so at any other
  # address it is filtered by its own shape: two dashes, plain or as %2D, and 64
  # hex digits.
  #
  # The look-behind keeps a long run of dashes from being scanned again from every
  # character.
  SHARE_TOKEN = %r{(?<![^/?#\s])[^/?#\s]*(?:-|%2D){2}\h{64}}i
  # As deep as JSON.generate goes. A value that contains itself has no end.
  MAX_DEPTH = 100

  module_function

  # The string with each token replaced by the mark.
  def text(string, mark)
    string.scrub.gsub(SHARE_LINK, "\\1#{mark}").gsub(SHARE_TOKEN, mark)
  rescue StandardError
    mark
  end

  # The same for the strings inside hashes and arrays. Any other value is
  # returned as it is, or as the block makes it.
  def deep(value, mark, &other)
    other ||= :itself
    walk(value, mark, 0, &other)
  rescue StandardError
    mark
  end

  def walk(value, mark, depth, &)
    raise ArgumentError, 'nested too deeply' if depth > MAX_DEPTH

    case value
    when String then text(value, mark)
    when Hash then value.transform_values { |inner| walk(inner, mark, depth + 1, &) }
    when Array then value.map { |inner| walk(inner, mark, depth + 1, &) }
    else yield(value)
    end
  end
  private_class_method :walk
end

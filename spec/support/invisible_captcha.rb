# frozen_string_literal: true

# The invisible_captcha timestamp check rejects forms submitted "too fast".
# Specs POST directly without rendering the form first (no session timestamp),
# so disable the timing trap and rely on the honeypot field assertions instead.
InvisibleCaptcha.timestamp_enabled = false

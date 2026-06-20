# frozen_string_literal: true

# Disable the JS-injected spinner token. It depends on an inline script running
# to mirror a session value, which is fragile under Turbo navigation and risks
# false-positive lockouts of real users. The honeypot field + submit-timing trap
# (plus Cloudflare Turnstile) already cover bot signups.
InvisibleCaptcha.spinner_enabled = false

# frozen_string_literal: true

# Rack 3 trusts the RFC 7239 `Forwarded` header ahead of the `X-Forwarded-*`
# family when it works out a request's client address, scheme and host. The
# platform router in front of this app sets `X-Forwarded-For` and
# `X-Forwarded-Proto` itself but passes a client's own `Forwarded` header
# through untouched, so anything read from it is whatever the client typed.
# Ignore it: only the headers the router writes are consulted.
Rack::Request.forwarded_priority = [:x_forwarded]

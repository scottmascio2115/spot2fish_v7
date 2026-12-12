# frozen_string_literal: true

# This configuration file will be evaluated by Puma. The top-level methods that
# are invoked here are part of Puma's configuration DSL. For more information
# about methods provided by the DSL, see https://puma.io/puma/Puma/DSL.html.
#
# Puma starts a configurable number of processes (workers) and each process
# serves each request in a thread from an internal thread pool.
#
# You can control the number of workers using ENV["WEB_CONCURRENCY"]. You
# should only set this value when you want to run 2 or more workers. The
# default is already 1.
#
# The ideal number of threads per worker depends both on how much time the
# application spends waiting for IO operations and on how much you wish to
# prioritize throughput over latency.
#
# As a rule of thumb, increasing the number of threads will increase how much
# traffic a given process can handle (throughput), but due to CRuby's
# Global VM Lock (GVL) it has diminishing returns and will degrade the
# response time (latency) of the application.
#
# The default is set to 3 threads as it's deemed a decent compromise between
# throughput and latency for the average Rails application.
#
# Any libraries that use a connection pool or another resource pool should
# be configured to provide at least as many connections as the number of
# threads. This includes Active Record's `pool` parameter in `database.yml`.
threads_count = ENV.fetch('RAILS_MAX_THREADS', 3)
threads threads_count, threads_count

# Specifies the `port` that Puma will listen on to receive requests; default is 3000.
# The host is pinned to IPv4: Puma 8 would otherwise pick `::` on machines with
# a routable IPv6 interface. 0.0.0.0 is what every earlier Puma bound here, and
# what the platform router is known to reach.
port ENV.fetch('PORT', 3000), '0.0.0.0'

# Allow puma to be restarted by `bin/rails restart` command.
plugin :tmp_restart

# One worker means single mode. Puma reads WEB_CONCURRENCY by itself, and would
# take "1" as cluster mode with one worker: a master plus one forked worker,
# which serves no more requests than single mode, holds about half as much
# memory again (245 MB against 158 MB after the same requests in the image the
# "Heroku build" workflow builds) and makes Puma warn at every boot. Nobody
# sets "1" by hand, but Heroku's Node.js buildpack exports WEB_CONCURRENCY on
# every dyno, sized from the dyno's memory, and on a 512 MB dyno that is 1.
# Two or more still means cluster mode.
workers 0 if ENV['WEB_CONCURRENCY'].to_s.strip == '1'

# Background jobs: run the Solid Queue supervisor inside this web process, so
# there is no separate worker dyno to pay for or to remember to start.
#
# On by default in production -- nothing has to be set. SOLID_QUEUE_IN_PUMA=0
# (or false/off/no) turns it off, e.g. if the queue ever moves to its own
# `bin/jobs` process; elsewhere SOLID_QUEUE_IN_PUMA=1 turns it on (development
# also needs SOLID_QUEUE_IN_DEV=1, see config/environments/development.rb).
#
# Mode: `async` by default. The worker, dispatcher and scheduler run as threads
# in this process instead of four forked processes, which is what fits a small
# dyno's memory; every job here is short network I/O. SOLID_QUEUE_SUPERVISOR_MODE=fork
# switches to Solid Queue's forked supervisor.
#
# Exactly one supervisor runs however many Puma workers there are: the plugin
# hooks Puma's launcher, which lives in the single-mode process or, in cluster
# mode (WEB_CONCURRENCY >= 2), in the master, never in the forked workers. The
# master only has the app loaded when it is preloaded, hence `preload_app!`
# (already Puma's default with two or more workers; a no-op in single mode).
#
# On SIGTERM Puma stops taking requests, then the plugin stops the supervisor:
# running jobs get SolidQueue.shutdown_timeout (config/application.rb) to
# finish, and any still running are handed back to the queue for the next boot.
rails_env = ENV['RAILS_ENV'] || ENV['RACK_ENV'] || 'development'
solid_queue_in_puma = ENV.fetch('SOLID_QUEUE_IN_PUMA') { rails_env == 'production' ? '1' : '0' }.strip.downcase

unless ['', '0', 'false', 'off', 'no'].include?(solid_queue_in_puma)
  plugin :solid_queue
  solid_queue_mode ENV.fetch('SOLID_QUEUE_SUPERVISOR_MODE', 'async') == 'fork' ? :fork : :async
  preload_app!
end

# Specify the PID file. Defaults to tmp/pids/server.pid in development.
# In other environments, only set the PID file if requested.
pidfile ENV['PIDFILE'] if ENV['PIDFILE']

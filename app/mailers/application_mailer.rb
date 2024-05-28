# frozen_string_literal: true

class ApplicationMailer < ActionMailer::Base
  default from: 'scott@spot2fish.com'
  layout 'mailer'
end

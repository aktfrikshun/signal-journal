class ApplicationMailer < ActionMailer::Base
  default from: ENV.fetch("MAILER_SENDER", "signals@example.com")
  layout "mailer"
end

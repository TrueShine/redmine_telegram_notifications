module RedmineTelegramNotifications
  # A background thread in the web server that sends the daily digests, due-tomorrow reminders,
  # "remind me later" messages and weekly group reports, and tidies old records,
  # so no cron job is needed. Set TELEGRAM_NOTIFICATIONS_SCHEDULER=0 to turn it off and run
  # `rake redmine:telegram:tick` from cron instead.
  module Scheduler
    INTERVAL = 60

    module_function

    def start
      return if @thread&.alive?
      return if ENV['TELEGRAM_NOTIFICATIONS_SCHEDULER'] == '0'

      @thread = Thread.new do
        Thread.current.name = 'telegram-notifications'
        loop do
          sleep INTERVAL
          tick
        end
      end
    end

    def tick
      Rails.application.executor.wrap do
        Digest.run_due
        Digest.run_due_reminders
        Reminders.run_due
        WeeklyReport.run_due
        if @last_cleanup.nil? || @last_cleanup < 1.hour.ago
          TelegramMessage.cleanup
          TelegramFailure.cleanup
          # Text people sent the bot is kept only while it can still become an issue.
          TelegramLink.where.not(draft: nil).find_each { |link| link.clear_draft! unless link.draft_hash }
          TelegramLinkToken.where('expires_at < ?', 1.day.ago).delete_all
          @last_cleanup = Time.current
        end
      end
    rescue StandardError => e
      Rails.logger.error "[redmine_telegram_notifications] scheduler: #{e.class}: #{e.message}"
    end
  end
end

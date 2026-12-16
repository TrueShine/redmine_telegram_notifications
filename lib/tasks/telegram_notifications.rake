namespace :redmine do
  namespace :telegram do
    desc 'Send due Telegram digests, reminders and weekly reports and clean up (for cron, when TELEGRAM_NOTIFICATIONS_SCHEDULER=0)'
    task tick: :environment do
      RedmineTelegramNotifications::Scheduler.tick
    end
  end
end

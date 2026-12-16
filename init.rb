require_relative 'lib/redmine_telegram_notifications/client'
require_relative 'lib/redmine_telegram_notifications/settings'
require_relative 'lib/redmine_telegram_notifications/actions'
require_relative 'lib/redmine_telegram_notifications/message'
require_relative 'lib/redmine_telegram_notifications/notifier'
require_relative 'lib/redmine_telegram_notifications/digest'
require_relative 'lib/redmine_telegram_notifications/reminders'
require_relative 'lib/redmine_telegram_notifications/weekly_report'
require_relative 'lib/redmine_telegram_notifications/callbacks'
require_relative 'lib/redmine_telegram_notifications/bot'
require_relative 'lib/redmine_telegram_notifications/inline_share'
require_relative 'lib/redmine_telegram_notifications/bot_photo'
require_relative 'lib/redmine_telegram_notifications/setup'
require_relative 'lib/redmine_telegram_notifications/scheduler'
require_relative 'lib/redmine_telegram_notifications/mailer_patch'
require_relative 'lib/redmine_telegram_notifications/group_notifier'
require_relative 'lib/redmine_telegram_notifications/settings_controller_patch'
require_relative 'lib/redmine_telegram_notifications/view_hook'

Redmine::Plugin.register :redmine_telegram_notifications do
  name 'Redmine Telegram Notifications'
  author 'TrueShine'
  description 'Sends each user the Redmine notifications they would get by email to their own Telegram chat'
  version '0.3.3'
  url 'https://github.com/TrueShine/redmine_telegram_notifications'
  author_url 'https://github.com/TrueShine'
  requires_redmine version_or_higher: '6.0'

  settings default: { 'bot_token' => '', 'bot_username' => '', 'default_time_zone' => 'Seoul',
                      'weekly_wday' => '5', 'weekly_hour' => '17', 'inline_scope' => 'public' },
           partial: 'settings/telegram_notifications'

  menu :admin_menu, :telegram_notifications, { controller: 'telegram_admin', action: 'index' },
       caption: :telegram_notifications_page_title, icon: 'message',
       html: { class: 'icon icon-telegram' }, after: :plugins
end

# A user's Telegram link goes with the user, and a project's group links with the project.
User.has_one :telegram_link, dependent: :delete unless User.reflect_on_association(:telegram_link)
unless Project.reflect_on_association(:telegram_group_links)
  Project.has_many :telegram_group_links, dependent: :delete_all
end
User.has_many :telegram_reminders, dependent: :delete_all unless User.reflect_on_association(:telegram_reminders)
Issue.has_many :telegram_reminders, dependent: :delete_all unless Issue.reflect_on_association(:telegram_reminders)

# Daily digests run in a thread of the web server only, not in rake tasks or consoles.
Rails.application.config.after_initialize do
  RedmineTelegramNotifications::Scheduler.start if defined?(Rails::Server)
end

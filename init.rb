require_relative 'lib/redmine_telegram_notifications/client'
require_relative 'lib/redmine_telegram_notifications/settings'
require_relative 'lib/redmine_telegram_notifications/message'
require_relative 'lib/redmine_telegram_notifications/notifier'
require_relative 'lib/redmine_telegram_notifications/bot'
require_relative 'lib/redmine_telegram_notifications/setup'
require_relative 'lib/redmine_telegram_notifications/mailer_patch'
require_relative 'lib/redmine_telegram_notifications/settings_controller_patch'
require_relative 'lib/redmine_telegram_notifications/view_hook'

Redmine::Plugin.register :redmine_telegram_notifications do
  name 'Redmine Telegram Notifications'
  author 'TrueShine'
  description 'Sends each user the Redmine notifications they would get by email to their own Telegram chat'
  version '0.1.0'
  url 'https://github.com/TrueShine/redmine_telegram_notifications'
  author_url 'https://github.com/TrueShine'
  requires_redmine version_or_higher: '6.0'

  settings default: { 'bot_token' => '', 'bot_username' => '' },
           partial: 'settings/telegram_notifications'
end

# A user's Telegram link goes with the user.
unless User.reflect_on_association(:telegram_link)
  User.has_one :telegram_link, dependent: :delete
end

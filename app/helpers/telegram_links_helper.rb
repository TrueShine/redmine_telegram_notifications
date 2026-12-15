module TelegramLinksHelper
  def telegram_bot_link
    url = RedmineTelegramNotifications::Settings.bot_url
    url ? link_to("@#{RedmineTelegramNotifications::Settings.bot_username}", url, target: '_blank', rel: 'noopener') : nil
  end
end

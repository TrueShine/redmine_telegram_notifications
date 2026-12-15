module TelegramLinksHelper
  def telegram_bot_link
    url = RedmineTelegramNotifications::Settings.bot_url
    url ? link_to("@#{RedmineTelegramNotifications::Settings.bot_username}", url, target: '_blank', rel: 'noopener') : nil
  end

  def telegram_hour_options
    (0..23).map { |h| [format('%02d:00', h), h] }
  end
end

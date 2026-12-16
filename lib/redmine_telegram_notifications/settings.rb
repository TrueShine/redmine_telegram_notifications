require 'openssl'

module RedmineTelegramNotifications
  module Settings
    module_function

    def all
      Setting.plugin_redmine_telegram_notifications || {}
    rescue StandardError
      {}
    end

    def bot_token
      all['bot_token'].to_s.strip
    end

    def bot_username
      all['bot_username'].to_s.strip
    end

    def configured?
      bot_token.present?
    end

    # Used for quiet hours and the daily digest when a user has no time zone of their own.
    def default_time_zone
      ActiveSupport::TimeZone[all['default_time_zone'].to_s.presence || 'Seoul'] || Time.zone
    end

    # Day of week (0 = Sunday) and hour, in the default time zone, of the groups' weekly report.
    def weekly_wday
      value = all['weekly_wday'].to_s
      value =~ /\A[0-6]\z/ ? value.to_i : 5
    end

    def weekly_hour
      value = all['weekly_hour'].to_s
      value =~ /\A\d{1,2}\z/ && value.to_i.between?(0, 23) ? value.to_i : 17
    end

    # Which issues people may share into other chats with "@bot 123":
    # 'public' (issues of public projects only), 'visible' (anything they can see) or 'off'.
    def inline_scope
      value = all['inline_scope'].to_s
      %w[public visible off].include?(value) ? value : 'public'
    end

    # Telegram sends this back in X-Telegram-Bot-Api-Secret-Token on every webhook call. It is
    # derived from the bot token, so it changes with the token and needs no storage of its own.
    def webhook_secret(token = bot_token)
      return nil if token.blank?

      OpenSSL::HMAC.hexdigest('SHA256', Rails.application.secret_key_base.to_s, "telegram-webhook:#{token}")
    end

    def bot_url
      bot_username.present? ? "https://t.me/#{bot_username}" : nil
    end

    # Absolute URLs built the same way as the links in Redmine's own mails.
    def url_for(options)
      Rails.application.routes.url_helpers.url_for(Mailer.default_url_options.merge(options))
    end
  end
end

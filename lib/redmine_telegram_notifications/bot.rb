module RedmineTelegramNotifications
  # Handles one update from the webhook. Returns the reply as a Bot API method call (a Hash the
  # webhook sends back in its response body) or nil for no reply.
  module Bot
    COMMANDS = %w[start status off on stop].freeze

    module_function

    def handle(update)
      message = update['message']
      return nil unless message.is_a?(Hash)

      chat = message['chat'] || {}
      return nil unless chat['type'] == 'private'

      chat_id = chat['id']
      return nil unless chat_id.is_a?(Integer)

      command = message['text'].to_s.strip[%r{\A/([a-z_]+)}i, 1].to_s.downcase
      link = TelegramLink.find_by(chat_id: chat_id)
      with_locale(link&.user) { respond(command, chat_id, link, message['from'] || {}) }
    end

    def respond(command, chat_id, link, from)
      case command
      when 'start'
        link ? reply(chat_id, status_text(link)) : link_offer(chat_id, from)
      when 'status'
        link ? reply(chat_id, status_text(link)) : reply(chat_id, t(:not_linked))
      when 'off', 'on'
        return reply(chat_id, t(:not_linked)) unless link

        link.update!(enabled: command == 'on')
        reply(chat_id, t(command == 'on' ? :turned_on : :turned_off))
      when 'stop'
        return reply(chat_id, t(:not_linked)) unless link

        link.destroy
        reply(chat_id, t(:unlinked))
      else
        reply(chat_id, link ? t(:help) : t(:not_linked))
      end
    end

    def link_offer(chat_id, from)
      name = [from['first_name'], from['last_name']].compact.join(' ').presence
      _record, plain = TelegramLinkToken.issue!(chat_id: chat_id, username: from['username'], name: name)
      url = Settings.url_for(controller: 'telegram_links', action: 'new', token: plain)
      reply(chat_id, t(:welcome, minutes: TelegramLinkToken::LIFETIME.in_minutes.to_i),
            reply_markup: { inline_keyboard: [[{ text: t(:link_button), url: url }]] })
    end

    def status_text(link)
      state = link.enabled? ? t(:state_on) : t(:state_off)
      t(:status, user: Message.h("#{link.user.name} (#{link.user.login})"), state: state)
    end

    def reply(chat_id, text, reply_markup: nil)
      call = { method: 'sendMessage', chat_id: chat_id, text: text, parse_mode: 'HTML',
               link_preview_options: { is_disabled: true } }
      call[:reply_markup] = reply_markup if reply_markup
      call
    end

    # Bot commands shown in Telegram's menu, in Redmine's default language.
    def commands
      with_locale(nil) do
        COMMANDS.map { |c| { command: c, description: t(:"command_#{c}") } }
      end
    end

    def t(key, **options)
      ::I18n.t("telegram_notifications.bot.#{key}", **options)
    end

    # A linked chat speaks its user's language; anything else uses Redmine's default language.
    def with_locale(user, &block)
      lang = user&.language.presence || Setting.default_language.presence || 'en'
      ::I18n.with_locale(::I18n.available_locales.map(&:to_s).include?(lang) ? lang : ::I18n.default_locale, &block)
    end
  end
end

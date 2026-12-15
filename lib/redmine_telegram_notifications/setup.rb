module RedmineTelegramNotifications
  # Points the bot at this Redmine: checks the token, registers the webhook and the command menu.
  module Setup
    module_function

    # Returns the bot's username. Raises Client::Error.
    def run!(token)
      me = Client.call('getMe', {}, token: token)
      Client.call('setWebhook', { url: webhook_url, secret_token: Settings.webhook_secret(token),
                                  allowed_updates: ['message'], drop_pending_updates: true }, token: token)
      Client.call('setMyCommands', { commands: Bot.commands }, token: token)
      me['username'].to_s
    end

    def remove!(token)
      Client.call('deleteWebhook', {}, token: token)
    end

    def webhook_url
      Settings.url_for(controller: 'telegram_webhook', action: 'receive')
    end

    # For the settings page: { url:, pending:, last_error: } or { error: }.
    def webhook_info
      info = Client.call('getWebhookInfo')
      { url: info['url'], pending: info['pending_update_count'], last_error: info['last_error_message'],
        last_error_at: info['last_error_date'] && Time.zone.at(info['last_error_date']) }
    rescue Client::Error => e
      { error: e.message }
    end
  end
end

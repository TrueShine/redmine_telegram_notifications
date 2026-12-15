require 'json'

# Receives updates from Telegram. Telegram proves itself with the secret token it was given in
# setWebhook; anything else gets 403. Replies go back in the response body as a Bot API call.
class TelegramWebhookController < ActionController::Base
  skip_forgery_protection

  def receive
    # This controller skips Redmine's ApplicationController, which normally refreshes the settings
    # cache at the start of each request; without it a token saved by another process goes unseen.
    Setting.check_cache
    expected = RedmineTelegramNotifications::Settings.webhook_secret
    given = request.headers['X-Telegram-Bot-Api-Secret-Token'].to_s
    unless expected && ActiveSupport::SecurityUtils.secure_compare(given, expected)
      head :forbidden
      return
    end

    update = JSON.parse(request.raw_post) rescue nil
    reply = update.is_a?(Hash) ? RedmineTelegramNotifications::Bot.handle(update) : nil
    reply ? render(json: reply) : head(:ok)
  rescue StandardError => e
    logger.error "[redmine_telegram_notifications] webhook: #{e.class}: #{e.message}"
    head :ok
  end
end

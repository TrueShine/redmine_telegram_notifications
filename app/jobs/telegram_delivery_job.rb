# Sends one message to one chat, outside the mail job, so a slow or broken Telegram never holds up
# email. Jobs still queued when Redmine restarts are lost; email is the record.
class TelegramDeliveryJob < ApplicationJob
  queue_as :default

  def perform(chat_id, text, reply_markup = nil, attempt = 1)
    RedmineTelegramNotifications::Client.send_message(chat_id, text, reply_markup: reply_markup)
  rescue RedmineTelegramNotifications::Client::Error => e
    case e.code
    when 400
      url = button_url(reply_markup)
      if url
        # Telegram refuses buttons whose URL it does not accept (a host without a dot, for example).
        # Send the link in the text instead so the notification still arrives.
        perform(chat_id, "#{text}\n#{ERB::Util.html_escape(url)}", nil, attempt)
      else
        log_failure(chat_id, e)
      end
    when 403
      # The user blocked the bot or deleted their account: stop sending to this chat.
      removed = TelegramLink.where(chat_id: chat_id).delete_all
      Rails.logger.info "[redmine_telegram_notifications] chat #{chat_id} refused messages, removed #{removed} link(s)"
    when 429
      if attempt == 1
        sleep([e.retry_after.to_i, 1].max.clamp(1, 60))
        perform(chat_id, text, reply_markup, 2)
      else
        log_failure(chat_id, e)
      end
    else
      log_failure(chat_id, e)
    end
  end

  private

  def button_url(reply_markup)
    return nil unless reply_markup.is_a?(Hash)

    reply_markup.dig('inline_keyboard', 0, 0, 'url').presence
  end

  def log_failure(chat_id, error)
    Rails.logger.error "[redmine_telegram_notifications] message to chat #{chat_id} failed: #{error.message}"
  end
end

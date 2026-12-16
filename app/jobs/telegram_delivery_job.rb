require 'json'
require 'erb'

# Sends one message to one chat, outside the mail job, so a slow or broken Telegram never holds up
# email. Jobs still queued when Redmine restarts are lost; email is the record.
#
# +payload+ is either plain text or a Hash:
#   'text'      ready-made text, or
#   'parts' + 'line'  a notification (see RedmineTelegramNotifications::Message)
#   'markup'    inline keyboard
#   'kind', 'issue_id'  let replies become notes and quick changes merge into one message
#   'silent'    deliver without sound (quiet hours)
#   'thread_id' the topic of a forum group to post in
class TelegramDeliveryJob < ApplicationJob
  queue_as :default

  M = RedmineTelegramNotifications::Message
  C = RedmineTelegramNotifications::Client

  def perform(chat_id, payload, attempt = 1)
    payload = { 'text' => payload.to_s } unless payload.is_a?(Hash)
    payload = payload.deep_stringify_keys
    return if merge_into_previous(chat_id, payload)

    text = payload['text'] || M.render(payload['parts'] || {}, [payload['line']].compact)
    result = C.send_message(chat_id, text, reply_markup: payload['markup'], silent: payload['silent'],
                                           thread_id: payload['thread_id'])
    remember(chat_id, result, payload)
  rescue C::Error => e
    handle_error(chat_id, payload, attempt, e)
  end

  private

  # A change to an issue that this chat heard about moments ago is added to that message instead
  # of sending a new one. Mentions and new issues always get their own message.
  def merge_into_previous(chat_id, payload)
    return false unless payload['kind'] == 'issue_updated' && payload['issue_id'] && payload['parts']

    previous = TelegramMessage.mergeable(chat_id, payload['issue_id'])
    return false unless previous

    lines = (previous.line_list + [payload['line']].compact).last(TelegramMessage::MAX_LINES)
    count = previous.count + 1
    C.edit_message(chat_id, previous.message_id, M.render(payload['parts'], lines, count),
                   reply_markup: payload['markup'])
    previous.update!(lines: lines.to_json, count: count)
    true
  rescue C::Error, ActiveRecord::ActiveRecordError => e
    Rails.logger.info "[redmine_telegram_notifications] could not merge into message in chat #{chat_id}: #{e.message}"
    false
  end

  def remember(chat_id, result, payload)
    return unless payload['issue_id'] && result.is_a?(Hash) && result['message_id']

    TelegramMessage.create!(chat_id: chat_id, message_id: result['message_id'], issue_id: payload['issue_id'],
                            kind: payload['kind'], parts: payload['parts']&.to_json,
                            lines: [payload['line']].compact.to_json)
  rescue ActiveRecord::ActiveRecordError => e
    Rails.logger.info "[redmine_telegram_notifications] could not record message in chat #{chat_id}: #{e.message}"
  end

  def handle_error(chat_id, payload, attempt, error)
    case error.code
    when 400
      if (new_id = error.migrate_to_chat_id)
        # A group became a supergroup and has a new id.
        TelegramGroupLink.where(chat_id: chat_id).update_all(chat_id: new_id)
        perform(new_id, payload, attempt) if attempt == 1
      elsif (url = button_url(payload['markup']))
        # Telegram refuses buttons whose URL it does not accept (a host without a dot, for example).
        # Send the link in the text instead so the notification still arrives.
        text = payload['text'] || M.render(payload['parts'] || {}, [payload['line']].compact)
        fallback = payload.merge('text' => "#{text}\n#{ERB::Util.html_escape(url)}", 'markup' => nil)
        fallback.delete('kind')
        perform(chat_id, fallback, attempt)
      else
        log_failure(chat_id, error)
      end
    when 403
      # The user blocked the bot, or the bot was removed from a group: stop sending to this chat.
      removed = TelegramLink.where(chat_id: chat_id).delete_all + TelegramGroupLink.where(chat_id: chat_id).delete_all
      Rails.logger.info "[redmine_telegram_notifications] chat #{chat_id} refused messages, removed #{removed} link(s)"
      TelegramFailure.record(chat_id, "#{error.description} (#{removed} link(s) removed)")
    when 429
      if attempt == 1
        sleep([error.retry_after.to_i, 1].max.clamp(1, 60))
        perform(chat_id, payload, 2)
      else
        log_failure(chat_id, error)
      end
    else
      log_failure(chat_id, error)
    end
  end

  def button_url(markup)
    return nil unless markup.is_a?(Hash)

    Array(markup['inline_keyboard']).flatten.detect { |b| b.is_a?(Hash) && b['url'].present? }&.dig('url')
  end

  def log_failure(chat_id, error)
    Rails.logger.error "[redmine_telegram_notifications] message to chat #{chat_id} failed: #{error.message}"
    TelegramFailure.record(chat_id, error.message)
  end
end

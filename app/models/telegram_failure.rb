# A message Telegram refused, kept for a while so admins can see what goes wrong.
class TelegramFailure < ApplicationRecord
  KEEP = 30.days

  def self.record(chat_id, error)
    create(chat_id: chat_id, error: error.to_s.truncate(500))
  rescue StandardError
    nil
  end

  def self.cleanup
    where('created_on < ?', KEEP.ago).delete_all
  end

  # The linked user or group for display, if the chat is still linked.
  def chat_label
    if (link = TelegramLink.find_by(chat_id: chat_id))
      link.user&.name || link.telegram_label
    elsif (group = TelegramGroupLink.find_by(chat_id: chat_id))
      group.chat_title.presence || chat_id.to_s
    else
      chat_id.to_s
    end
  end
end

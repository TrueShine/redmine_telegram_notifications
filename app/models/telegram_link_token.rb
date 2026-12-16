require 'digest'

# A one-time code the bot hands to a chat. Opening its link while logged in to Redmine, and
# confirming, links that chat to the Redmine account. Only a digest is stored.
class TelegramLinkToken < ApplicationRecord
  LIFETIME = 10.minutes

  scope :usable, -> { where(used_at: nil).where('expires_at > ?', Time.current) }

  # Returns [record, plain_token].
  def self.issue!(chat_id:, username: nil, name: nil, chat_type: 'private', chat_title: nil, message_thread_id: nil)
    where('expires_at < ?', Time.current - 1.day).delete_all
    plain = SecureRandom.urlsafe_base64(24)
    record = create!(token_digest: digest(plain), chat_id: chat_id, telegram_username: username,
                     telegram_name: name, chat_type: chat_type, chat_title: chat_title,
                     message_thread_id: message_thread_id,
                     expires_at: Time.current + LIFETIME)
    [record, plain]
  end

  def self.find_usable(plain, chat_type: 'private')
    return nil if plain.blank? || plain.to_s.length > 100

    usable.find_by(token_digest: digest(plain.to_s), chat_type: chat_type)
  end

  def self.digest(plain)
    Digest::SHA256.hexdigest(plain)
  end

  def telegram_label
    name = telegram_name.presence || telegram_username.presence || chat_id.to_s
    telegram_username.present? ? "#{name} (@#{telegram_username})" : name
  end
end

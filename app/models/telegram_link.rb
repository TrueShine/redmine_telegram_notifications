# One Redmine user's Telegram chat. One chat per user and one user per chat.
class TelegramLink < ApplicationRecord
  belongs_to :user

  validates :user_id, presence: true, uniqueness: true
  validates :chat_id, presence: true, uniqueness: true

  # Links +user+ to the chat in +token+, replacing whatever either side was linked to before.
  # Returns [link, users_who_lost_this_chat].
  def self.connect!(user, token)
    transaction do
      displaced = where(chat_id: token.chat_id).where.not(user_id: user.id).to_a
      displaced.each(&:destroy)
      link = find_or_initialize_by(user_id: user.id)
      link.chat_id = token.chat_id
      link.telegram_username = token.telegram_username
      link.telegram_name = token.telegram_name
      link.enabled = true
      link.save!
      token.update_columns(used_at: Time.current)
      [link, displaced.map(&:user).compact]
    end
  end

  def telegram_label
    name = telegram_name.presence || telegram_username.presence || chat_id.to_s
    telegram_username.present? ? "#{name} (@#{telegram_username})" : name
  end
end

# A Telegram group that gets a project's issue notifications.
class TelegramGroupLink < ApplicationRecord
  belongs_to :project
  belongs_to :created_by, class_name: 'User', optional: true

  validates :chat_id, presence: true
  validates :project_id, presence: true, uniqueness: { scope: :chat_id }

  def self.removable_by?(user, link)
    user.admin? || user.allowed_to?(:edit_project, link.project)
  end
end

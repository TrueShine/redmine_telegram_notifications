# "Remind me later" on an issue message: the bot sends the issue again at remind_at.
class TelegramReminder < ApplicationRecord
  belongs_to :user
  belongs_to :issue

  scope :due, ->(time = Time.current) { where('remind_at <= ?', time) }

  # Takes this reminder for sending. Returns false when another process got there first.
  def claim!
    self.class.where(id: id).delete_all == 1
  end
end

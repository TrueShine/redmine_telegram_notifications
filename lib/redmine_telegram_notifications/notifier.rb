module RedmineTelegramNotifications
  # Decides whether one recipient gets a Telegram message and queues it. Never raises: a failure
  # here must not stop the email.
  module Notifier
    module_function

    def notify(user, kind, title:, url:, project: nil, actor: nil, summary: nil)
      return unless Settings.configured?
      return unless user.is_a?(User) && user.active?
      # Mail rules may include the user's own changes; a message about your own edit is only noise.
      return if actor && actor.id == user.id

      link = TelegramLink.find_by(user_id: user.id, enabled: true)
      return unless link

      text = Message.build(kind: kind, title: title, project: project, actor: actor, summary: summary)
      TelegramDeliveryJob.perform_later(link.chat_id, text, Message.button(url))
    rescue StandardError => e
      Rails.logger.error "[redmine_telegram_notifications] #{kind} for user ##{user.try(:id)}: #{e.class}: #{e.message}"
      nil
    end
  end
end

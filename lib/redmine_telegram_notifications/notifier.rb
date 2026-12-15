module RedmineTelegramNotifications
  # Decides whether one recipient gets a Telegram message and queues it. Never raises: a failure
  # here must not stop the email.
  module Notifier
    module_function

    def notify(user, kind, title:, url:, project: nil, actor: nil, summary: nil, issue: nil)
      return unless Settings.configured?
      return unless user.is_a?(User) && user.active?
      # Mail rules may include the user's own changes; a message about your own edit is only noise.
      return if actor && actor.id == user.id

      link = TelegramLink.find_by(user_id: user.id, enabled: true)
      return unless link&.wants?(kind)

      markup = issue ? Message.issue_buttons(issue, user, url) : Message.button(url)
      TelegramDeliveryJob.perform_later(
        link.chat_id,
        'parts' => Message.parts(kind: kind, title: title, project: project),
        'line' => Message.line(actor: actor, summary: summary),
        'markup' => markup, 'kind' => kind.to_s, 'issue_id' => issue&.id,
        'silent' => link.quiet_now?
      )
    rescue StandardError => e
      Rails.logger.error "[redmine_telegram_notifications] #{kind} for user ##{user.try(:id)}: #{e.class}: #{e.message}"
      nil
    end
  end
end

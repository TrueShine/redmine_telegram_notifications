module RedmineTelegramNotifications
  # Sends the "remind me later" messages whose time has come.
  module Reminders
    module_function

    def run_due(time = Time.current)
      return 0 unless Settings.configured?

      sent = 0
      TelegramReminder.due(time).includes(:user, :issue).find_each do |reminder|
        next unless reminder.claim!

        sent += 1 if deliver(reminder, time)
      end
      sent
    end

    # Goes out even while notifications are off: the user asked for this one.
    def deliver(reminder, time)
      user = reminder.user
      issue = reminder.issue
      link = TelegramLink.find_by(user_id: reminder.user_id, chat_id: reminder.chat_id)
      return false unless link && user&.active? && issue&.visible?(user)

      Bot.with_locale(user) do
        text = "#{Message.h(::I18n.t('telegram_notifications.actions.reminder_title'))}\n#{Bot.issue_text(issue)}"
        TelegramDeliveryJob.perform_later(
          link.chat_id, 'text' => text, 'markup' => Message.issue_buttons(issue, user, Message.issue_url(issue)),
                        'kind' => 'reminder', 'issue_id' => issue.id, 'silent' => link.quiet_now?(time)
        )
      end
      true
    end
  end
end

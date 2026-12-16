# Downloads a file someone sent the bot and attaches it to an issue as them, then tells them how it
# went. +file+ is { 'file_id', 'name', 'content_type', 'size' } (see Bot.file_of).
class TelegramFileJob < ApplicationJob
  queue_as :default

  def perform(user_id, chat_id, issue_id, file, caption)
    user = User.active.find_by(id: user_id)
    issue = Issue.find_by(id: issue_id)
    return unless user && issue && file.is_a?(Hash)

    file = file.stringify_keys
    ::I18n.with_locale(RedmineTelegramNotifications::Digest.locale_for(user)) do
      ok, error = attach(user, issue, file, caption)
      text, markup = if ok
                       journal = issue.journals.where(user_id: user.id).order(:id).last
                       url = RedmineTelegramNotifications::Message.issue_url(issue, anchor: journal && "change-#{journal.id}")
                       [bot_t(:file_done, issue: h("##{issue.id}"), name: h(file['name'])),
                        RedmineTelegramNotifications::Message.button(url)]
                     else
                       [bot_t(:file_failed, name: h(file['name']), error: h(error)), nil]
                     end
      RedmineTelegramNotifications::Client.send_message(chat_id, text, reply_markup: markup)
    end
  rescue RedmineTelegramNotifications::Client::Error => e
    Rails.logger.error "[redmine_telegram_notifications] file for issue ##{issue_id} in chat #{chat_id}: #{e.message}"
  end

  private

  def attach(user, issue, file, caption)
    data = RedmineTelegramNotifications::Client.download(file['file_id'])
    RedmineTelegramNotifications::Actions.attach_file(issue, user, data, file['name'], file['content_type'], caption)
  rescue RedmineTelegramNotifications::Client::Error => e
    [false, e.code == 413 || e.description.include?('too big') ? bot_t(:file_too_big, limit: '20 MB') : e.description]
  end

  def bot_t(key, **options)
    ::I18n.t("telegram_notifications.bot.#{key}", **options)
  end

  def h(text)
    RedmineTelegramNotifications::Message.h(text)
  end
end

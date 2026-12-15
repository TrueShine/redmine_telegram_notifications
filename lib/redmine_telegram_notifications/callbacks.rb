module RedmineTelegramNotifications
  # Presses on the quick-action buttons under issue messages:
  #   tg:a:<issue>           assign to me
  #   tg:s:<issue>           show the statuses I may set
  #   tg:st:<issue>:<status> set that status
  #   tg:b:<issue>           back to the normal buttons
  # Every change is made as the linked user with Redmine's permission and workflow checks.
  module Callbacks
    module_function

    def handle(query)
      data = query['data'].to_s
      message = query['message'] || {}
      chat_id = message.dig('chat', 'id')
      return answer(query, nil) unless data.start_with?('tg:') && chat_id.is_a?(Integer)

      link = TelegramLink.find_by(chat_id: chat_id)
      return Bot.with_locale(nil) { answer(query, Bot.t(:not_linked)) } unless link && link.user&.active?

      Bot.with_locale(link.user) { dispatch(query, data, link, message['message_id']) }
    end

    def dispatch(query, data, link, message_id)
      _, action, issue_id, status_id = data.split(':')
      user = link.user
      issue = Issue.visible(user).find_by(id: issue_id.to_i)
      return answer(query, t(:not_allowed)) unless issue

      case action
      when 'a'
        ok, error = Actions.assign_to_self(issue, user)
        restore_buttons(link, message_id, issue.reload)
        answer(query, ok ? t(:assigned) : error)
      when 's'
        statuses = Actions.allowed_statuses(issue, user)
        return answer(query, t(:no_statuses)) if statuses.empty?

        edit_markup(link, message_id, status_keyboard(issue, statuses))
        answer(query, nil)
      when 'st'
        ok, error = Actions.change_status(issue, user, status_id)
        issue.reload
        restore_buttons(link, message_id, issue)
        answer(query, ok ? t(:status_changed, status: issue.status.name) : error)
      when 'b'
        restore_buttons(link, message_id, issue)
        answer(query, nil)
      else
        answer(query, nil)
      end
    end

    def status_keyboard(issue, statuses)
      rows = statuses.map { |s| { 'text' => s.name, 'callback_data' => "tg:st:#{issue.id}:#{s.id}" } }.each_slice(2).to_a
      rows << [{ 'text' => ::I18n.t('telegram_notifications.back_button'), 'callback_data' => "tg:b:#{issue.id}" }]
      { 'inline_keyboard' => rows }
    end

    def restore_buttons(link, message_id, issue)
      edit_markup(link, message_id, Message.issue_buttons(issue, link.user, Message.issue_url(issue)))
    end

    def edit_markup(link, message_id, markup)
      Client.edit_markup(link.chat_id, message_id, markup) if message_id
    rescue Client::Error => e
      # "message is not modified" and messages older than 48 hours land here; the change itself stands.
      Rails.logger.info "[redmine_telegram_notifications] could not update buttons in chat #{link.chat_id}: #{e.message}"
    end

    def answer(query, text)
      call = { method: 'answerCallbackQuery', callback_query_id: query['id'] }
      call[:text] = text.to_s.truncate(190) if text.present?
      call
    end

    def t(key, **options)
      ::I18n.t("telegram_notifications.actions.#{key}", **options)
    end
  end
end

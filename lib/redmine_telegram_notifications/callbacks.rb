module RedmineTelegramNotifications
  # Presses on the buttons the bot puts under its messages:
  #   tg:a:<issue>              assign to me
  #   tg:s:<issue>              show the statuses I may set
  #   tg:st:<issue>:<status>    set that status
  #   tg:t:<issue>              show the time presets
  #   tg:th:<issue>:<hours>     log that much time today
  #   tg:z:<issue>              show the "remind me later" choices
  #   tg:zz:<issue>:<when>      remind me (1h, 3h, tm = tomorrow morning)
  #   tg:w:<issue>              watch or stop watching (also in groups)
  #   tg:b:<issue>              back to the normal buttons
  #   tg:np:<project>           create the pending draft as an issue in that project
  #   tg:nx                     drop the pending draft
  #   tg:dp:<project>           make that project the default for new issues
  # The person pressing is found by their Telegram user id, which in a private chat is the chat id.
  # Every change is made as their linked Redmine user, with Redmine's permission and workflow checks.
  module Callbacks
    TIME_PRESETS = %w[0.5 1 2 4].freeze
    SNOOZES = %w[1h 3h tm].freeze

    module_function

    def handle(query)
      data = query['data'].to_s
      message = query['message'] || {}
      chat = message['chat'] || {}
      return answer(query, nil) unless data.start_with?('tg:') && chat['id'].is_a?(Integer)

      link = TelegramLink.find_by(chat_id: query.dig('from', 'id'))
      unless link && link.user&.active?
        return Bot.with_locale(nil) { answer(query, Bot.t(:not_linked_button), url: start_url) }
      end

      private_chat = chat['type'] == 'private'
      Bot.with_locale(link.user) do
        action = data.split(':')[1]
        # In a group only watching makes sense: the other buttons edit the message everyone sees.
        next answer(query, nil) unless private_chat || action == 'w'

        dispatch(query, data, link, message['message_id'])
      end
    end

    def dispatch(query, data, link, message_id)
      _, action, id, extra = data.split(':')
      case action
      when 'np' then return create_from_draft(query, link, message_id, id)
      when 'nx'
        link.clear_draft!
        edit_text(link, message_id, Message.h(t(:draft_dropped)))
        return answer(query, nil)
      when 'dp' then return set_default_project(query, link, message_id, id)
      end

      user = link.user
      issue = Issue.visible(user).find_by(id: id.to_i)
      return answer(query, t(:not_allowed)) unless issue

      case action
      when 'a'
        ok, error = Actions.assign_to_self(issue, user)
        restore_buttons(link, message_id, issue.reload)
        answer(query, ok ? t(:assigned) : error)
      when 's'
        statuses = Actions.allowed_statuses(issue, user)
        return answer(query, t(:no_statuses)) if statuses.empty?

        edit_markup(link, message_id, choice_keyboard(issue, statuses.map { |s| [s.name, "tg:st:#{issue.id}:#{s.id}"] }))
        answer(query, nil)
      when 'st'
        ok, error = Actions.change_status(issue, user, extra)
        issue.reload
        restore_buttons(link, message_id, issue)
        answer(query, ok ? t(:status_changed, status: issue.status.name) : error)
      when 't'
        return answer(query, t(:not_allowed)) unless Actions.can_log_time?(issue, user)

        choices = TIME_PRESETS.map { |h| [t(:hours, hours: h), "tg:th:#{issue.id}:#{h}"] }
        edit_markup(link, message_id, choice_keyboard(issue, choices, per_row: 4))
        answer(query, t(:time_hint))
      when 'th'
        ok, result = Actions.log_time(issue, user, TIME_PRESETS.include?(extra) ? extra : '')
        restore_buttons(link, message_id, issue)
        answer(query, ok ? t(:time_logged, hours: format_hours(result.hours), issue: "##{issue.id}",
                                             activity: result.activity&.name) : result)
      when 'z'
        choices = SNOOZES.map { |code| [t(:"snooze_#{code}"), "tg:zz:#{issue.id}:#{code}"] }
        edit_markup(link, message_id, choice_keyboard(issue, choices, per_row: 3))
        answer(query, nil)
      when 'zz'
        at = snooze_time(link, extra)
        return answer(query, nil) unless at

        TelegramReminder.create!(chat_id: link.chat_id, user_id: user.id, issue_id: issue.id, remind_at: at)
        restore_buttons(link, message_id, issue)
        answer(query, t(:snoozed, time: at.in_time_zone(link.time_zone).strftime('%m/%d %H:%M')))
      when 'w'
        ok, result = Actions.toggle_watch(issue, user)
        answer(query, ok ? t(result, issue: "##{issue.id}") : result)
      when 'b'
        restore_buttons(link, message_id, issue)
        answer(query, nil)
      else
        answer(query, nil)
      end
    end

    def create_from_draft(query, link, message_id, project_id)
      draft = link.draft_hash
      unless draft
        edit_text(link, message_id, Message.h(t(:draft_expired)))
        return answer(query, nil)
      end

      user = link.user
      project = Actions.addable_projects(user).detect { |p| p.id == project_id.to_i }
      return answer(query, t(:not_allowed)) unless project

      ok, result = Actions.create_issue(user, project, draft['subject'], draft['description'])
      unless ok
        form = Settings.url_for(controller: 'issues', action: 'new', project_id: project.identifier,
                                issue: { subject: draft['subject'], description: draft['description'] })
        edit_text(link, message_id, Message.h(t(:create_failed, error: result)), Message.button(form))
        return answer(query, nil)
      end

      issue = result
      link.clear_draft!
      link.update_columns(default_project_id: project.id) unless link.default_project_id
      TelegramFileJob.perform_later(user.id, link.chat_id, issue.id, draft['file'], nil) if draft['file'].is_a?(Hash)
      text = [Message.h(t(:created, issue: "##{issue.id}", project: project.name)),
              "<b>#{Message.h(issue.subject)}</b>", '', Message.h(Bot.t(:reply_hint))].join("\n")
      edit_text(link, message_id, text, Message.issue_buttons(issue, user, Message.issue_url(issue)))
      TelegramMessage.create(chat_id: link.chat_id, message_id: message_id, issue_id: issue.id, kind: 'issue_created')
      answer(query, t(:created_short, issue: "##{issue.id}"))
    end

    def set_default_project(query, link, message_id, project_id)
      project = Actions.addable_projects(link.user).detect { |p| p.id == project_id.to_i }
      return answer(query, t(:not_allowed)) unless project

      link.update_columns(default_project_id: project.id)
      edit_text(link, message_id, Message.h(t(:default_project_set, project: project.name)))
      answer(query, nil)
    end

    # When "later" means: in an hour, in three hours, or tomorrow at the user's digest hour.
    def snooze_time(link, code, now = Time.current)
      case code
      when '1h' then now + 1.hour
      when '3h' then now + 3.hours
      when 'tm'
        tomorrow = link.local_time(now).to_date + 1
        tomorrow.in_time_zone(link.time_zone).change(hour: link.digest_hour)
      end
    end

    def format_hours(hours)
      value = hours.to_f
      value == value.round ? value.round.to_s : value.round(2).to_s
    end

    def choice_keyboard(issue, choices, per_row: 2)
      rows = choices.map { |text, data| { 'text' => text, 'callback_data' => data } }.each_slice(per_row).to_a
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

    def edit_text(link, message_id, text, markup = nil)
      Client.edit_message(link.chat_id, message_id, text, reply_markup: markup) if message_id
    rescue Client::Error => e
      Rails.logger.info "[redmine_telegram_notifications] could not edit message in chat #{link.chat_id}: #{e.message}"
    end

    def start_url
      Settings.bot_url && "#{Settings.bot_url}?start=link"
    end

    def answer(query, text, url: nil)
      call = { method: 'answerCallbackQuery', callback_query_id: query['id'] }
      call[:text] = text.to_s.truncate(190) if text.present?
      call[:url] = url if url
      call
    end

    def t(key, **options)
      ::I18n.t("telegram_notifications.actions.#{key}", **options)
    end
  end
end

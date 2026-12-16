module RedmineTelegramNotifications
  # "@bot 123" or "@bot words" in any chat: pick an issue and post a short card about it there.
  # Everyone in that chat sees the card, so by default only issues of public projects can be shared
  # (plugin setting inline_scope). Private issues are never offered.
  module InlineShare
    LIMIT = 20

    module_function

    def handle(query)
      call = { method: 'answerInlineQuery', inline_query_id: query['id'], cache_time: 10, is_personal: true,
               results: [] }
      return call if Settings.inline_scope == 'off'

      link = TelegramLink.find_by(chat_id: query.dig('from', 'id'))
      unless link && link.user&.active?
        Bot.with_locale(nil) { call[:button] = { text: Bot.t(:link_button), start_parameter: 'link' } }
        return call
      end

      Bot.with_locale(link.user) do
        call[:results] = issues(link.user, query['query'].to_s.strip).map { |issue| article(issue) }
      end
      call
    end

    def issues(user, text)
      scope = shareable(user).includes(:project, :status, :tracker, :assigned_to)
      scope = if text.empty?
                scope.where(assigned_to_id: [user.id] + user.group_ids).merge(Issue.open)
              else
                Bot.search_scope(user, text).merge(scope)
              end
      scope.reorder('issues.updated_on DESC').limit(LIMIT).to_a
    end

    def shareable(user)
      scope = Issue.visible(user).where(is_private: false)
      scope = scope.where(projects: { is_public: true }) if Settings.inline_scope == 'public'
      scope
    end

    def article(issue)
      { type: 'article', id: issue.id.to_s,
        title: "##{issue.id} #{issue.subject}".truncate(120),
        description: "#{issue.project.name} · #{issue.status.name}",
        input_message_content: { message_text: Bot.issue_text(issue, with_notes: false), parse_mode: 'HTML',
                                 link_preview_options: { is_disabled: true } },
        reply_markup: Message.button(Message.issue_url(issue)) }
    end
  end
end

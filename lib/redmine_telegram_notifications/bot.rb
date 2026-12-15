module RedmineTelegramNotifications
  # Handles one update from the webhook. Returns the reply as a Bot API method call (a Hash the
  # webhook sends back in its response body) or nil for no reply.
  module Bot
    COMMANDS = %w[start my issue status off on stop].freeze
    GROUP_COMMANDS = %w[link unlink status].freeze
    MY_LIMIT = 15

    module_function

    def handle(update)
      return Callbacks.handle(update['callback_query']) if update['callback_query'].is_a?(Hash)

      message = update['message']
      return nil unless message.is_a?(Hash)

      chat = message['chat'] || {}
      chat_id = chat['id']
      return nil unless chat_id.is_a?(Integer)

      case chat['type']
      when 'private' then handle_private(message, chat_id)
      when 'group', 'supergroup' then handle_group(message, chat)
      end
    end

    # ---- one-to-one chat

    def handle_private(message, chat_id)
      link = TelegramLink.find_by(chat_id: chat_id)
      with_locale(link&.user) do
        if link && message['reply_to_message'].is_a?(Hash) && !command_of(message)
          reply_as_note(link, message)
        else
          respond(command_of(message).to_s, chat_id, link, message)
        end
      end
    end

    def respond(command, chat_id, link, message)
      from = message['from'] || {}
      return (link ? reply(chat_id, status_text(link)) : link_offer(chat_id, from)) if command == 'start'
      return reply(chat_id, t(:not_linked)) unless link

      case command
      when 'status' then reply(chat_id, status_text(link))
      when 'off', 'on'
        link.update!(enabled: command == 'on')
        reply(chat_id, t(command == 'on' ? :turned_on : :turned_off))
      when 'stop'
        link.destroy
        reply(chat_id, t(:unlinked))
      when 'my' then reply(chat_id, my_issues_text(link.user), reply_markup: Message.button(my_issues_url))
      when 'issue' then show_issue(link, command_argument(message))
      else reply(chat_id, t(:help))
      end
    end

    def link_offer(chat_id, from)
      name = [from['first_name'], from['last_name']].compact.join(' ').presence
      _record, plain = TelegramLinkToken.issue!(chat_id: chat_id, username: from['username'], name: name)
      url = Settings.url_for(controller: 'telegram_links', action: 'new', token: plain)
      reply(chat_id, t(:welcome, minutes: TelegramLinkToken::LIFETIME.in_minutes.to_i),
            reply_markup: { inline_keyboard: [[{ text: t(:link_button), url: url }]] })
    end

    # A reply to a message about an issue becomes a note on that issue.
    def reply_as_note(link, message)
      chat_id = link.chat_id
      record = TelegramMessage.find_by(chat_id: chat_id, message_id: message.dig('reply_to_message', 'message_id'))
      issue = record&.issue
      return reply(chat_id, t(:reply_unknown)) unless issue
      return reply(chat_id, t(:reply_text_only)) if message['text'].to_s.strip.empty?

      ok, error = Actions.add_note(issue, link.user, message['text'])
      return reply(chat_id, t(:reply_failed, error: Message.h(error))) unless ok

      journal = issue.journals.where(user_id: link.user.id).order(:id).last
      url = Message.issue_url(issue, anchor: journal && "change-#{journal.id}")
      reply(chat_id, t(:reply_done, issue: Message.h("##{issue.id}")), reply_markup: Message.button(url))
    end

    def show_issue(link, argument)
      chat_id = link.chat_id
      id = argument.to_s[/\d+/].to_i
      return reply(chat_id, t(:issue_usage)) if id.zero?

      issue = Issue.visible(link.user).find_by(id: id)
      return reply(chat_id, t(:issue_not_found, id: id)) unless issue

      result = Client.send_message(chat_id, issue_text(issue),
                                   reply_markup: Message.issue_buttons(issue, link.user, Message.issue_url(issue)))
      TelegramMessage.create(chat_id: chat_id, message_id: result['message_id'], issue_id: issue.id, kind: 'issue_view')
      nil
    rescue Client::Error => e
      reply(chat_id, t(:reply_failed, error: Message.h(e.message)))
    end

    def issue_text(issue)
      h = ->(s) { Message.h(s) }
      lines = ["[#{h.(issue.project.name)}] #{h.(issue.tracker.name)} ##{issue.id}", "<b>#{h.(issue.subject)}</b>"]
      facts = ["#{::I18n.t(:field_status)}: #{h.(issue.status.name)}",
               "#{::I18n.t(:field_assigned_to)}: #{h.(issue.assigned_to&.name || '-')}",
               "#{::I18n.t(:field_priority)}: #{h.(issue.priority&.name)}"]
      facts << "#{::I18n.t(:field_due_date)}: #{h.(::I18n.l(issue.due_date))}" if issue.due_date
      lines << facts.join(' · ')
      last = issue.journals.where.not(notes: [nil, '']).where(private_notes: false).order(:id).last
      lines << "#{h.(last.user.name)}: #{h.(Message.excerpt(last.notes, 200))}" if last
      lines << ''
      lines << h.(t(:reply_hint))
      lines.join("\n")
    end

    def my_issues_text(user)
      scope = Digest.assigned_open(user)
      total = scope.count
      return t(:my_none) if total.zero?

      issues = scope.reorder(Arel.sql('CASE WHEN issues.due_date IS NULL THEN 1 ELSE 0 END, issues.due_date'))
                    .limit(MY_LIMIT).to_a
      lines = ["<b>#{Message.h(t(:my_title, count: total))}</b>"]
      issues.each { |issue| lines << "#{Digest.issue_line(issue)} [#{Message.h(issue.status.name)}]" }
      lines << Message.h(t(:more, count: total - MY_LIMIT)) if total > MY_LIMIT
      lines.join("\n")
    end

    def my_issues_url
      Settings.url_for(controller: 'issues', action: 'index', set_filter: 1, assigned_to_id: 'me', status_id: 'o',
                       sort: 'due_date,priority:desc')
    end

    def status_text(link)
      state = link.enabled? ? t(:state_on) : t(:state_off)
      t(:status, user: Message.h("#{link.user.name} (#{link.user.login})"), state: state)
    end

    # ---- groups

    def handle_group(message, chat)
      command = command_of(message)
      return nil unless GROUP_COMMANDS.include?(command)

      chat_id = chat['id']
      with_locale(nil) do
        case command
        when 'link'
          _record, plain = TelegramLinkToken.issue!(chat_id: chat_id, chat_type: 'group', chat_title: chat['title'])
          url = Settings.url_for(controller: 'telegram_links', action: 'group_new', token: plain)
          reply(chat_id, t(:group_welcome, minutes: TelegramLinkToken::LIFETIME.in_minutes.to_i),
                reply_markup: { inline_keyboard: [[{ text: t(:group_link_button), url: url }]] })
        when 'unlink' then group_unlink(chat_id, message['from'] || {})
        when 'status' then reply(chat_id, group_status_text(chat_id))
        end
      end
    end

    def group_unlink(chat_id, from)
      links = TelegramGroupLink.where(chat_id: chat_id).includes(:project).to_a
      return reply(chat_id, t(:group_none)) if links.empty?

      user = TelegramLink.find_by(chat_id: from['id'])&.user
      return reply(chat_id, t(:group_unlink_who)) unless user

      removable = links.select { |l| TelegramGroupLink.removable_by?(user, l) }
      return reply(chat_id, t(:group_unlink_denied)) if removable.empty?

      removable.each(&:destroy)
      reply(chat_id, t(:group_unlinked, projects: Message.h(removable.map { |l| l.project.name }.join(', '))))
    end

    def group_status_text(chat_id)
      links = TelegramGroupLink.where(chat_id: chat_id).includes(:project).to_a
      return t(:group_none) if links.empty?

      lines = [t(:group_status_title)]
      links.each do |l|
        lines << "• #{Message.h(l.project.name)} (#{l.include_updates? ? t(:group_with_updates) : t(:group_new_only)})"
      end
      lines.join("\n")
    end

    # ---- helpers

    # "/issue@my_bot 12" → "issue"; nil when the text is not a command.
    def command_of(message)
      message['text'].to_s.strip[%r{\A/([a-z_]+)(?:@\w+)?}i, 1]&.downcase
    end

    def command_argument(message)
      message['text'].to_s.strip.sub(%r{\A/\S+\s*}, '')
    end

    def reply(chat_id, text, reply_markup: nil)
      call = { method: 'sendMessage', chat_id: chat_id, text: text, parse_mode: 'HTML',
               link_preview_options: { is_disabled: true } }
      call[:reply_markup] = reply_markup if reply_markup
      call
    end

    # Bot command menus: one for private chats, one for groups. In Redmine's default language.
    def commands
      with_locale(nil) { COMMANDS.map { |c| { command: c, description: t(:"command_#{c}") } } }
    end

    def group_commands
      with_locale(nil) { GROUP_COMMANDS.map { |c| { command: c, description: t(:"group_command_#{c}") } } }
    end

    def t(key, **options)
      ::I18n.t("telegram_notifications.bot.#{key}", **options)
    end

    # A linked chat speaks its user's language; anything else uses Redmine's default language.
    def with_locale(user, &block)
      ::I18n.with_locale(Digest.locale_for(user), &block)
    end
  end
end

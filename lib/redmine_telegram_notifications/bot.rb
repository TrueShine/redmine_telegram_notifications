module RedmineTelegramNotifications
  # Handles one update from the webhook. Returns the reply as a Bot API method call (a Hash the
  # webhook sends back in its response body) or nil for no reply.
  module Bot
    COMMANDS = %w[start new my find issue time project status off on stop].freeze
    GROUP_COMMANDS = %w[link unlink status].freeze
    MY_LIMIT = 15
    FIND_LIMIT = 10
    PROJECT_BUTTONS = 30
    DRAFT_PROJECT_BUTTONS = 8
    # Default names for files Telegram sends without one.
    FILE_KINDS = { 'document' => 'file', 'video' => 'video.mp4', 'audio' => 'audio.mp3',
                   'voice' => 'voice.ogg', 'animation' => 'animation.mp4', 'video_note' => 'video.mp4' }.freeze

    module_function

    def handle(update)
      return Callbacks.handle(update['callback_query']) if update['callback_query'].is_a?(Hash)
      return InlineShare.handle(update['inline_query']) if update['inline_query'].is_a?(Hash)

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
      command = command_of(message)
      with_locale(link&.user) do
        replied = message['reply_to_message'].is_a?(Hash)
        if link && replied && command.nil?
          reply_to_issue(link, message)
        elsif link && replied && command == 'time'
          time_on_replied(link, message)
        elsif link && command.nil? && (text_of(message).present? || file_of(message))
          offer_draft(link, draft_from(message))
        else
          respond(command.to_s, chat_id, link, message)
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
      when 'find' then find(link, command_argument(message))
      when 'new' then new_issue(link, message)
      when 'time' then time_command(link, command_argument(message))
      when 'project' then project_picker(link)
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

    # A reply to a message about an issue: text becomes a note, a file becomes an attachment.
    def reply_to_issue(link, message)
      chat_id = link.chat_id
      issue = replied_issue(link, message)
      return reply(chat_id, t(:reply_unknown)) unless issue

      if (file = file_of(message))
        return upload(link, issue, file, message['caption'])
      end
      return reply(chat_id, t(:reply_text_only)) if message['text'].to_s.strip.empty?

      ok, error = Actions.add_note(issue, link.user, message['text'])
      return reply(chat_id, t(:reply_failed, error: Message.h(error))) unless ok

      journal = issue.journals.where(user_id: link.user.id).order(:id).last
      url = Message.issue_url(issue, anchor: journal && "change-#{journal.id}")
      reply(chat_id, t(:reply_done, issue: Message.h("##{issue.id}")), reply_markup: Message.button(url))
    end

    def replied_issue(link, message)
      record = TelegramMessage.find_by(chat_id: link.chat_id, message_id: message.dig('reply_to_message', 'message_id'))
      issue = record&.issue
      issue if issue&.visible?(link.user)
    end

    # Files are downloaded in a job: they can take a while, and Telegram does not wait for long.
    def upload(link, issue, file, caption)
      error = file_size_error(file)
      return reply(link.chat_id, error) if error

      TelegramFileJob.perform_later(link.user.id, link.chat_id, issue.id, file, caption)
      reply(link.chat_id, t(:file_uploading, issue: Message.h("##{issue.id}")))
    end

    def file_size_error(file)
      size = file['size'].to_i
      return t(:file_too_big, limit: '20 MB') if size > Client::MAX_DOWNLOAD

      max = Setting.attachment_max_size.to_i.kilobytes
      return t(:file_too_big, limit: ActiveSupport::NumberHelper.number_to_human_size(max)) if max.positive? && size > max

      nil
    end

    def show_issue(link, argument)
      chat_id = link.chat_id
      id = argument.to_s[/\d+/].to_i
      return reply(chat_id, t(:issue_usage)) if id.zero?

      issue = Issue.visible(link.user).find_by(id: id)
      return reply(chat_id, t(:issue_not_found, id: id)) unless issue

      send_about_issue(link, issue, issue_text(issue), 'issue_view')
    end

    # Sends a message with the issue buttons right away, so a reply to it can become a note.
    def send_about_issue(link, issue, text, kind)
      result = Client.send_message(link.chat_id, text,
                                   reply_markup: Message.issue_buttons(issue, link.user, Message.issue_url(issue)))
      TelegramMessage.create(chat_id: link.chat_id, message_id: result['message_id'], issue_id: issue.id, kind: kind)
      nil
    rescue Client::Error => e
      reply(link.chat_id, t(:reply_failed, error: Message.h(e.message)))
    end

    def issue_text(issue, with_notes: true)
      h = ->(s) { Message.h(s) }
      lines = ["[#{h.(issue.project.name)}] #{h.(issue.tracker.name)} ##{issue.id}", "<b>#{h.(issue.subject)}</b>"]
      facts = ["#{::I18n.t(:field_status)}: #{h.(issue.status.name)}",
               "#{::I18n.t(:field_assigned_to)}: #{h.(issue.assigned_to&.name || '-')}",
               "#{::I18n.t(:field_priority)}: #{h.(issue.priority&.name)}"]
      facts << "#{::I18n.t(:field_due_date)}: #{h.(::I18n.l(issue.due_date))}" if issue.due_date
      lines << facts.join(' · ')
      return lines.join("\n") unless with_notes

      last = issue.journals.where.not(notes: [nil, '']).where(private_notes: false).order(:id).last
      lines << "#{h.(last.user.name)}: #{h.(Message.excerpt(last.notes, 200))}" if last
      lines << ''
      lines << h.(t(:reply_hint))
      lines.join("\n")
    end

    # ---- new issues

    # "/new subject" goes straight to the default project; without one, the user picks a project.
    def new_issue(link, message)
      draft = draft_from(message, command_argument(message))
      return reply(link.chat_id, t(:new_usage)) if draft['subject'].blank?

      project = link.default_project
      return offer_draft(link, draft, ask: false) unless project && Actions.addable_projects(link.user).include?(project)

      ok, result = Actions.create_issue(link.user, project, draft['subject'], draft['description'])
      unless ok
        form = Settings.url_for(controller: 'issues', action: 'new', project_id: project.identifier,
                                issue: { subject: draft['subject'], description: draft['description'] })
        return reply(link.chat_id, Message.h(Callbacks.t(:create_failed, error: result)), reply_markup: Message.button(form))
      end

      issue = result
      TelegramFileJob.perform_later(link.user.id, link.chat_id, issue.id, draft['file'], nil) if draft['file']
      text = [Message.h(Callbacks.t(:created, issue: "##{issue.id}", project: project.name)),
              "<b>#{Message.h(issue.subject)}</b>", '', Message.h(t(:reply_hint))].join("\n")
      send_about_issue(link, issue, text, 'issue_created')
    end

    # Anything the user sends that is not a command may become an issue: keep it and ask where.
    def offer_draft(link, draft, ask: true)
      projects = Actions.addable_projects(link.user)
      return reply(link.chat_id, "#{t(:no_projects)}\n\n#{t(:help)}") if projects.empty?

      link.store_draft!(draft)
      default = link.default_project
      projects = ([default] & projects) + (projects - [default])
      rows = projects.first(DRAFT_PROJECT_BUTTONS).map { |p| [{ 'text' => p.name.truncate(40), 'callback_data' => "tg:np:#{p.id}" }] }
      rows << [{ 'text' => t(:draft_cancel), 'callback_data' => 'tg:nx' }]
      intro = ask ? t(:draft_offer) : t(:draft_pick)
      lines = [Message.h(intro), "<b>#{Message.h(draft['subject'])}</b>"]
      lines << Message.h(t(:draft_with_file, name: draft['file']['name'])) if draft['file']
      lines << Message.h(draft['file_error']) if draft['file_error']
      lines << Message.h(t(:draft_more_projects, count: projects.size - DRAFT_PROJECT_BUTTONS)) if projects.size > DRAFT_PROJECT_BUTTONS
      reply(link.chat_id, lines.join("\n"), reply_markup: { 'inline_keyboard' => rows })
    end

    # Subject from the first line, the whole text as description when there is more than one line
    # or the message was forwarded from someone.
    def draft_from(message, text = nil)
      text = (text || text_of(message)).to_s.strip
      file = file_of(message)
      first = text.lines.first.to_s.strip
      rest = text.lines.drop(1).join.strip
      subject = first.presence || (file && t(:file_subject, name: file['name']))
      origin = forward_origin(message)
      description = []
      description << t(:forwarded_from, name: origin) if origin
      description << (origin ? text : rest) if origin || rest.present?
      draft = { 'subject' => subject.to_s.truncate(255), 'description' => description.join("\n\n").presence }
      if file && (error = file_size_error(file))
        draft['file_error'] = error
      elsif file
        draft['file'] = file
      end
      draft
    end

    def forward_origin(message)
      origin = message['forward_origin']
      return nil unless origin.is_a?(Hash)

      case origin['type']
      when 'user' then [origin.dig('sender_user', 'first_name'), origin.dig('sender_user', 'last_name')].compact.join(' ')
      when 'hidden_user' then origin['sender_user_name']
      when 'chat' then origin.dig('sender_chat', 'title')
      when 'channel' then origin.dig('chat', 'title')
      end.presence
    end

    def project_picker(link)
      projects = Actions.addable_projects(link.user)
      return reply(link.chat_id, t(:no_projects)) if projects.empty?

      rows = projects.first(PROJECT_BUTTONS).map { |p| [{ 'text' => p.name.truncate(40), 'callback_data' => "tg:dp:#{p.id}" }] }
      current = link.default_project && projects.include?(link.default_project) ? link.default_project.name : t(:no_default_project)
      reply(link.chat_id, t(:project_pick, current: Message.h(current)), reply_markup: { 'inline_keyboard' => rows })
    end

    # ---- time

    # "/time 123 1.5 what I did"
    def time_command(link, argument)
      id, hours, comments = argument.to_s.strip.split(/\s+/, 3)
      issue = id.to_s =~ /\A#?\d+\z/ && Issue.visible(link.user).find_by(id: id.delete('#').to_i)
      return reply(link.chat_id, t(:time_usage)) unless issue && hours

      log_time(link, issue, hours, comments)
    end

    # "/time 1.5 what I did" as a reply to an issue message.
    def time_on_replied(link, message)
      issue = replied_issue(link, message)
      return reply(link.chat_id, t(:reply_unknown)) unless issue

      hours, comments = command_argument(message).strip.split(/\s+/, 2)
      return reply(link.chat_id, t(:time_usage)) unless hours

      log_time(link, issue, hours, comments)
    end

    def log_time(link, issue, hours, comments)
      ok, result = Actions.log_time(issue, link.user, hours, comments)
      return reply(link.chat_id, t(:time_failed, error: Message.h(result))) unless ok

      text = t(:time_done, issue: Message.h("##{issue.id}"), hours: Callbacks.format_hours(result.hours),
                           activity: Message.h(result.activity&.name))
      url = Settings.url_for(controller: 'timelog', action: 'index', issue_id: issue.id)
      reply(link.chat_id, text, reply_markup: Message.button(url))
    end

    # ---- lists

    def find(link, query)
      query = query.to_s.strip
      return reply(link.chat_id, t(:find_usage)) if query.empty?

      scope = search_scope(link.user, query)
      total = scope.count
      url = Settings.url_for(controller: 'search', action: 'index', q: query, issues: 1)
      return reply(link.chat_id, t(:find_none, query: Message.h(query)), reply_markup: Message.button(url)) if total.zero?

      issues = scope.reorder(Arel.sql('issue_statuses.is_closed, issues.updated_on DESC')).limit(FIND_LIMIT).to_a
      lines = ["<b>#{Message.h(t(:find_title, query: query, count: total))}</b>"]
      issues.each { |issue| lines << "#{Digest.issue_line(issue, show_due: false)} [#{Message.h(issue.status.name)}]" }
      lines << Message.h(t(:more, count: total - FIND_LIMIT)) if total > FIND_LIMIT
      reply(link.chat_id, lines.join("\n"), reply_markup: Message.button(url))
    end

    def search_scope(user, query)
      scope = Issue.visible(user).joins(:status).includes(:project, :status)
      pattern = "%#{ActiveRecord::Base.sanitize_sql_like(query.downcase)}%"
      if query =~ /\A#?(\d+)\z/
        scope.where('issues.id = ? OR LOWER(issues.subject) LIKE ?', ::Regexp.last_match(1).to_i, pattern)
      else
        scope.where('LOWER(issues.subject) LIKE ?', pattern)
      end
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
      # In a forum group the answer goes to the topic the command came from.
      thread_id = message['is_topic_message'] ? message['message_thread_id'] : nil
      with_locale(nil) do
        case command
        when 'link'
          _record, plain = TelegramLinkToken.issue!(chat_id: chat_id, chat_type: 'group', chat_title: chat['title'],
                                                    message_thread_id: thread_id)
          url = Settings.url_for(controller: 'telegram_links', action: 'group_new', token: plain)
          reply(chat_id, t(:group_welcome, minutes: TelegramLinkToken::LIFETIME.in_minutes.to_i),
                reply_markup: { inline_keyboard: [[{ text: t(:group_link_button), url: url }]] }, thread_id: thread_id)
        when 'unlink' then group_unlink(chat_id, message['from'] || {}, thread_id)
        when 'status' then reply(chat_id, group_status_text(chat_id), thread_id: thread_id)
        end
      end
    end

    def group_unlink(chat_id, from, thread_id)
      links = TelegramGroupLink.where(chat_id: chat_id).includes(:project).to_a
      return reply(chat_id, t(:group_none), thread_id: thread_id) if links.empty?

      user = TelegramLink.find_by(chat_id: from['id'])&.user
      return reply(chat_id, t(:group_unlink_who), thread_id: thread_id) unless user

      removable = links.select { |l| TelegramGroupLink.removable_by?(user, l) }
      return reply(chat_id, t(:group_unlink_denied), thread_id: thread_id) if removable.empty?

      removable.each(&:destroy)
      reply(chat_id, t(:group_unlinked, projects: Message.h(removable.map { |l| l.project.name }.join(', '))),
            thread_id: thread_id)
    end

    def group_status_text(chat_id)
      links = TelegramGroupLink.where(chat_id: chat_id).includes(:project).to_a
      return t(:group_none) if links.empty?

      lines = [t(:group_status_title)]
      links.each do |l|
        extras = [l.include_updates? ? t(:group_with_updates) : t(:group_new_only)]
        extras << l.description_of_filters if l.filtered?
        extras << t(:group_weekly) if l.weekly_report?
        extras << t(:group_topic) if l.message_thread_id
        lines << "• #{Message.h(l.project.name)} (#{Message.h(extras.join(' · '))})"
      end
      lines.join("\n")
    end

    # ---- helpers

    def text_of(message)
      (message['text'] || message['caption']).to_s
    end

    # "/issue@my_bot 12" → "issue"; nil when the text is not a command.
    def command_of(message)
      text_of(message).strip[%r{\A/([a-z_]+)(?:@\w+)?}i, 1]&.downcase
    end

    def command_argument(message)
      text_of(message).strip.sub(%r{\A/\S+\s*}, '')
    end

    # The file in a message, as { 'file_id', 'name', 'content_type', 'size' }, or nil.
    def file_of(message)
      if message['photo'].is_a?(Array) && message['photo'].any?
        photo = message['photo'].max_by { |p| p['file_size'].to_i * 10_000 + p['width'].to_i }
        stamp = Time.at(message['date'].to_i).utc.strftime('%Y%m%d-%H%M%S')
        return { 'file_id' => photo['file_id'], 'name' => "photo-#{stamp}.jpg", 'content_type' => 'image/jpeg',
                 'size' => photo['file_size'].to_i }
      end

      FILE_KINDS.each do |kind, default_name|
        f = message[kind]
        next unless f.is_a?(Hash) && f['file_id'].present?

        name = f['file_name'].presence || default_name
        return { 'file_id' => f['file_id'], 'name' => name.to_s.truncate(200),
                 'content_type' => f['mime_type'].presence, 'size' => f['file_size'].to_i }
      end
      nil
    end

    def reply(chat_id, text, reply_markup: nil, thread_id: nil)
      call = { method: 'sendMessage', chat_id: chat_id, text: text, parse_mode: 'HTML',
               link_preview_options: { is_disabled: true } }
      call[:reply_markup] = reply_markup if reply_markup
      call[:message_thread_id] = thread_id if thread_id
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

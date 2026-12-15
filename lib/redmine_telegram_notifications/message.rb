require 'erb'
require 'json'

module RedmineTelegramNotifications
  # Builds notification messages in Telegram's HTML mode.
  #
  # A message is kept as parts (project, label, title) plus detail lines, so that quick successive
  # changes to one issue can be merged into one message later.
  module Message
    SUMMARY_LENGTH = 300

    module_function

    # Call with the recipient's locale set (inside the mailer it already is).
    def parts(kind:, title:, project: nil)
      { 'label' => ::I18n.t("telegram_notifications.kinds.#{kind}", default: kind.to_s.humanize),
        'project' => project&.name, 'title' => title.to_s }
    end

    def line(actor: nil, summary: nil)
      [actor&.name, excerpt(summary)].compact.join(': ').presence
    end

    def render(parts, lines = [], count = 1)
      label = count > 1 ? "#{parts['label']} (#{count})" : parts['label'].to_s
      head = parts['project'].present? ? "[#{h(parts['project'])}] #{h(label)}" : h(label)
      out = [head, "<b>#{h(parts['title'])}</b>"]
      out.concat(Array(lines).compact.map { |l| h(l) })
      out.join("\n")
    end

    # The link goes in a button under the message (see #button), not in the text.
    def build(kind:, title:, project: nil, actor: nil, summary: nil)
      render(parts(kind: kind, title: title, project: project), [line(actor: actor, summary: summary)].compact)
    end

    # An inline keyboard with one "Open in Redmine" button, labelled in the current locale.
    def button(url)
      { 'inline_keyboard' => [[open_button(url)]] }
    end

    def open_button(url)
      { 'text' => ::I18n.t('telegram_notifications.open_button', default: 'Open in Redmine'), 'url' => url.to_s }
    end

    # Open button plus the quick actions +user+ may take on +issue+.
    def issue_buttons(issue, user, url)
      rows = [[open_button(url)]]
      actions = []
      if Actions.can_assign_to_self?(issue, user)
        actions << { 'text' => ::I18n.t('telegram_notifications.assign_button'), 'callback_data' => "tg:a:#{issue.id}" }
      end
      if Actions.allowed_statuses(issue, user).any?
        actions << { 'text' => ::I18n.t('telegram_notifications.status_button'), 'callback_data' => "tg:s:#{issue.id}" }
      end
      rows << actions if actions.any?
      { 'inline_keyboard' => rows }
    end

    def excerpt(text, length = SUMMARY_LENGTH)
      text = text.to_s.gsub(/\s+/, ' ').strip
      text.empty? ? nil : text.truncate(length)
    end

    def h(text)
      ERB::Util.html_escape(text.to_s)
    end

    def issue_url(issue, anchor: nil)
      Settings.url_for(controller: 'issues', action: 'show', id: issue.id, anchor: anchor)
    end
  end
end

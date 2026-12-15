require 'erb'

module RedmineTelegramNotifications
  # Builds the text of one notification in Telegram's HTML mode.
  module Message
    SUMMARY_LENGTH = 300

    module_function

    # Call inside the mailer (or with the recipient's locale set) so the labels use their language.
    # The link goes in a button under the message (see #button), not in the text.
    def build(kind:, title:, project: nil, actor: nil, summary: nil)
      label = ::I18n.t("telegram_notifications.kinds.#{kind}", default: kind.to_s.humanize)
      head = project ? "[#{h(project.name)}] #{h(label)}" : h(label)
      lines = [head, "<b>#{h(title)}</b>"]
      text = excerpt(summary)
      detail = [actor&.name, text].compact.map { |s| h(s) }.join(': ')
      lines << detail if detail.present?
      lines.join("\n")
    end

    # An inline keyboard with one "Open in Redmine" button, labelled in the current locale.
    def button(url)
      label = ::I18n.t('telegram_notifications.open_button', default: 'Open in Redmine')
      { 'inline_keyboard' => [[{ 'text' => label, 'url' => url.to_s }]] }
    end

    def excerpt(text)
      text = text.to_s.gsub(/\s+/, ' ').strip
      text.empty? ? nil : text.truncate(SUMMARY_LENGTH)
    end

    def h(text)
      ERB::Util.html_escape(text.to_s)
    end
  end
end

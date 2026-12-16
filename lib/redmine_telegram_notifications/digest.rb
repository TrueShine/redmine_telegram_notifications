module RedmineTelegramNotifications
  # The morning summary: open issues assigned to the user (or their groups) that are overdue,
  # due today or due within three days, and optionally the most important of the rest.
  module Digest
    SOON_DAYS = 3
    PER_SECTION = 10
    OTHERS_LIMIT = 5

    module_function

    # Sends the digest to every linked user whose time has come. Safe to run from several
    # processes at once: each link is claimed before sending.
    def run_due(time = Time.current)
      return 0 unless Settings.configured?

      sent = 0
      TelegramLink.where(enabled: true, digest_enabled: true).includes(:user).find_each do |link|
        next unless link.user&.active? && link.digest_due?(time)
        next unless link.claim_digest!(time)

        sent += 1 if deliver(link, time)
      end
      sent
    end

    # "Due tomorrow" reminders for linked users who do not get the digest.
    def run_due_reminders(time = Time.current)
      return 0 unless Settings.configured?

      sent = 0
      TelegramLink.where(enabled: true, due_reminder_enabled: true, digest_enabled: false).includes(:user)
                  .find_each do |link|
        next unless link.user&.active? && link.due_reminder_due?(time)
        next unless link.claim_due_reminder!(time)

        sent += 1 if deliver_due_reminder(link, time)
      end
      sent
    end

    def deliver_due_reminder(link, time = Time.current)
      user = link.user
      ::I18n.with_locale(locale_for(user)) do
        tomorrow = link.local_time(time).to_date + 1
        issues = assigned_open(user).where(due_date: tomorrow).order(:priority_id, :id)
        count = issues.count
        return false if count.zero?

        lines = ["<b>#{Message.h(t(:due_tomorrow, date: ::I18n.l(tomorrow, format: :long), count: count))}</b>"]
        issues.limit(PER_SECTION).each { |issue| lines << issue_line(issue, show_due: false) }
        lines << Message.h(t(:more, count: count - PER_SECTION)) if count > PER_SECTION
        lines << ''
        lines << Message.h(t(:due_tomorrow_hint))
        url = Settings.url_for(controller: 'issues', action: 'index', set_filter: 1, assigned_to_id: 'me',
                               status_id: 'o', due_date: tomorrow.to_s)
        TelegramDeliveryJob.perform_later(link.chat_id, 'text' => lines.join("\n"), 'markup' => Message.button(url),
                                                        'silent' => link.quiet_now?(time))
        true
      end
    end

    def deliver(link, time = Time.current)
      user = link.user
      text = nil
      url = nil
      ::I18n.with_locale(locale_for(user)) do
        text = build(user, link.local_time(time).to_date, include_others: link.digest_include_others?)
        url = Settings.url_for(controller: 'issues', action: 'index', set_filter: 1, assigned_to_id: 'me',
                               status_id: 'o', sort: 'due_date,priority:desc')
        TelegramDeliveryJob.perform_later(link.chat_id, 'text' => text, 'markup' => Message.button(url),
                                                        'silent' => link.quiet_now?(time)) if text
      end
      text.present?
    end

    # Returns nil when there is nothing to report: nothing overdue or due soon, and, with
    # include_others, no other open issue assigned either.
    def build(user, today, include_others: false)
      scope = assigned_open(user)
      overdue = scope.where('issues.due_date < ?', today).order('issues.due_date')
      due_today = scope.where(due_date: today)
      soon = scope.where('issues.due_date > ? AND issues.due_date <= ?', today, today + SOON_DAYS).order('issues.due_date')
      others = include_others ? others_of(scope, today) : scope.none
      return nil if overdue.none? && due_today.none? && soon.none? && others.none?

      out = ["<b>#{Message.h(t(:title, date: ::I18n.l(today, format: :long)))}</b>"]
      out.concat(section(t(:overdue), overdue, show_due: true))
      out.concat(section(t(:today), due_today, show_due: false))
      out.concat(section(t(:soon, days: SOON_DAYS), soon, show_due: true))
      out.concat(section(t(:others), others, show_due: true, limit: OTHERS_LIMIT))
      out << ''
      out << Message.h(t(:open_total, count: scope.count))
      out.join("\n")
    end

    def assigned_open(user)
      Issue.visible(user).open.where(assigned_to_id: [user.id] + user.group_ids).includes(:project, :status)
    end

    # Assigned open issues not in the dated sections (no due date, or due later), most
    # important first.
    def others_of(scope, today)
      scope.where('issues.due_date IS NULL OR issues.due_date > ?', today + SOON_DAYS)
           .joins(:priority).reorder('enumerations.position DESC, issues.updated_on DESC')
    end

    def section(title, issues, show_due:, limit: PER_SECTION)
      count = issues.count
      return [] if count.zero?

      lines = ['', "<b>#{Message.h(title)} (#{count})</b>"]
      issues.limit(limit).each { |issue| lines << issue_line(issue, show_due: show_due) }
      lines << Message.h(t(:more, count: count - limit)) if count > limit
      lines
    end

    def issue_line(issue, show_due: true)
      link = %(<a href="#{Message.h(Message.issue_url(issue))}">##{issue.id}</a>)
      due = show_due && issue.due_date ? " · #{Message.h(::I18n.l(issue.due_date, format: :short))}" : ''
      "• #{link} <i>#{Message.h(issue.project.name)}</i> · #{Message.h(issue.subject.to_s.truncate(80))}#{due}"
    end

    def locale_for(user)
      lang = user&.language.presence || Setting.default_language.presence || 'en'
      ::I18n.available_locales.map(&:to_s).include?(lang) ? lang : ::I18n.default_locale
    end

    def t(key, **options)
      ::I18n.t("telegram_notifications.digest.#{key}", **options)
    end
  end
end

module RedmineTelegramNotifications
  # A weekly summary of a project's issues, posted to the groups that asked for it: what was closed
  # and created in the last seven days and what is overdue. Private issues are left out, and the
  # group's tracker and priority filters apply.
  module WeeklyReport
    PER_SECTION = 5

    module_function

    def run_due(time = Time.current)
      return 0 unless Settings.configured?

      sent = 0
      TelegramGroupLink.where(weekly_report: true).includes(:project).find_each do |group|
        next unless group.project&.active? && group.weekly_due?(time)
        next unless group.claim_weekly!(time)

        deliver(group, time)
        sent += 1
      end
      sent
    end

    def deliver(group, time = Time.current)
      ::I18n.with_locale(Digest.locale_for(nil)) do
        url = Settings.url_for(controller: 'issues', action: 'index', project_id: group.project.identifier,
                               set_filter: 1, status_id: '*', sort: 'updated_on:desc')
        TelegramDeliveryJob.perform_later(group.chat_id, 'text' => build(group, time), 'markup' => Message.button(url),
                                                         'thread_id' => group.message_thread_id)
      end
    end

    # In Redmine's default language: a group has no one language of its own.
    def build(group, time = Time.current)
      ::I18n.with_locale(Digest.locale_for(nil)) { build_text(group, time) }
    end

    def build_text(group, time)
      zone = TelegramGroupLink.time_zone
      today = time.in_time_zone(zone).to_date
      from = today - 6
      since = from.in_time_zone(zone).beginning_of_day
      issues = scope(group)
      closed = issues.joins(:status).where(issue_statuses: { is_closed: true }).where('issues.closed_on >= ?', since)
                     .reorder('issues.closed_on DESC')
      created = issues.where('issues.created_on >= ?', since).reorder('issues.created_on DESC')
      overdue = issues.open.where('issues.due_date < ?', today).reorder('issues.due_date')

      out = ["<b>#{Message.h(t(:title, project: group.project.name))}</b>",
             Message.h("#{::I18n.l(from, format: :short)} – #{::I18n.l(today, format: :short)}")]
      out << Message.h(t(:filtered, filters: group.description_of_filters)) if group.filtered?
      out.concat(section(t(:closed), closed))
      out.concat(section(t(:created), created))
      out.concat(section(t(:overdue), overdue, show_due: true))
      out << ''
      out << Message.h(t(:open_total, count: issues.open.count))
      out.join("\n")
    end

    def scope(group)
      issues = Issue.where(project_id: group.project_id, is_private: false).includes(:project, :status)
      issues = issues.where(tracker_id: group.tracker_id_list) if group.tracker_id_list.any?
      if (min = group.min_priority)
        issues = issues.joins(:priority).where('enumerations.position >= ?', min.position)
      end
      issues
    end

    def section(title, issues, show_due: false)
      count = issues.count
      lines = ['', "<b>#{Message.h(title)} (#{count})</b>"]
      return lines + [Message.h(t(:none))] if count.zero?

      issues.limit(PER_SECTION).each { |issue| lines << Digest.issue_line(issue, show_due: show_due) }
      lines << Message.h(t(:more, count: count - PER_SECTION)) if count > PER_SECTION
      lines
    end

    def t(key, **options)
      ::I18n.t("telegram_notifications.weekly.#{key}", **options)
    end
  end
end

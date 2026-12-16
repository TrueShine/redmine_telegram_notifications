module RedmineTelegramNotifications
  # Posts a project's issue activity to the Telegram groups linked to it. Private issues and
  # private notes are never posted: everyone in the group can read the messages.
  module GroupNotifier
    module_function

    def issue_created(issue)
      return unless Settings.configured? && issue.notify? && !issue.is_private?

      links = TelegramGroupLink.where(project_id: issue.project_id).to_a
      return if links.empty?

      deliver(links, issue, :issue_added, issue.author, issue.description, Message.issue_url(issue))
    rescue StandardError => e
      Rails.logger.error "[redmine_telegram_notifications] group notice for issue ##{issue.try(:id)}: #{e.class}: #{e.message}"
    end

    def journal_created(journal)
      issue = journal.journalized
      return unless Settings.configured? && issue.is_a?(Issue) && journal.notify?
      return if issue.is_private? || journal.private_notes?

      links = TelegramGroupLink.where(project_id: issue.project_id, include_updates: true).to_a
      return if links.empty?

      summary = journal.notes.presence || status_change(journal)
      return if summary.blank?

      deliver(links, issue, :issue_updated, journal.user, summary,
              Message.issue_url(issue, anchor: "change-#{journal.id}"))
    rescue StandardError => e
      Rails.logger.error "[redmine_telegram_notifications] group notice for journal ##{journal.try(:id)}: #{e.class}: #{e.message}"
    end

    # Each group may narrow what it gets by tracker and priority, and may post into one topic.
    def deliver(links, issue, kind, actor, summary, url)
      links = links.select { |link| link.matches?(issue) }
      return if links.empty?

      ::I18n.with_locale(Digest.locale_for(nil)) do
        payload = { 'parts' => Message.parts(kind: kind, title: issue.to_s, project: issue.project),
                    'line' => Message.line(actor: actor, summary: summary),
                    'markup' => Message.group_buttons(issue, url), 'kind' => kind.to_s, 'issue_id' => issue.id }
        links.each do |link|
          TelegramDeliveryJob.perform_later(link.chat_id, payload.merge('thread_id' => link.message_thread_id))
        end
      end
    end

    def status_change(journal)
      detail = journal.details.detect { |d| d.property == 'attr' && d.prop_key == 'status_id' }
      return nil unless detail

      ::I18n.with_locale(Digest.locale_for(nil)) do
        "#{::I18n.t(:field_status)}: #{IssueStatus.find_by(id: detail.old_value)} → #{IssueStatus.find_by(id: detail.value)}"
      end
    end
  end

  module IssueGroupPatch
    def self.prepended(base)
      base.after_create_commit :telegram_group_notify
    end

    private

    def telegram_group_notify
      GroupNotifier.issue_created(self)
    end
  end

  module JournalGroupPatch
    def self.prepended(base)
      base.after_create_commit :telegram_group_notify
    end

    private

    def telegram_group_notify
      GroupNotifier.journal_created(self)
    end
  end
end

Issue.prepend RedmineTelegramNotifications::IssueGroupPatch unless Issue <= RedmineTelegramNotifications::IssueGroupPatch
Journal.prepend RedmineTelegramNotifications::JournalGroupPatch unless Journal <= RedmineTelegramNotifications::JournalGroupPatch

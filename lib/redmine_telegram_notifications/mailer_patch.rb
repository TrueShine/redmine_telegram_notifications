module RedmineTelegramNotifications
  # Redmine builds one mail per recipient (Mailer#issue_add(user, issue) and so on), after it has
  # applied the admin's notified events and each user's own mail settings. Hooking in here gives
  # Telegram exactly the same recipients as email. The builder runs even when email delivery is
  # not configured. Account mails (password, activation, security) are deliberately not hooked.
  module MailerPatch
    def issue_add(user, issue)
      telegram_safely do
        kind = telegram_mentioned?(issue, user, nil, issue.description) ? :issue_mentioned : :issue_added
        Notifier.notify(user, kind, project: issue.project, actor: issue.author, title: issue.to_s,
                        summary: issue.description, url: url_for(issue.event_url), issue: issue)
      end
      super
    end

    def issue_edit(user, journal)
      telegram_safely do
        issue = journal.journalized
        kind = telegram_mentioned_in_journal?(journal, user) ? :issue_mentioned : :issue_updated
        Notifier.notify(user, kind, project: issue.project, actor: journal.user, title: issue.to_s,
                        summary: telegram_journal_summary(journal), url: url_for(journal.event_url), issue: issue)
      end
      super
    end

    def wiki_content_added(user, wiki_content)
      telegram_safely { telegram_notify_wiki(user, :wiki_added, wiki_content) }
      super
    end

    def wiki_content_updated(user, wiki_content)
      telegram_safely { telegram_notify_wiki(user, :wiki_updated, wiki_content) }
      super
    end

    def news_added(user, news)
      telegram_safely do
        Notifier.notify(user, :news_added, project: news.project, actor: news.author, title: news.title,
                        summary: news.summary.presence || news.description, url: url_for(news.event_url))
      end
      super
    end

    def news_comment_added(user, comment)
      telegram_safely do
        news = comment.commented
        Notifier.notify(user, :news_comment, project: news.project, actor: comment.author, title: news.title,
                        summary: comment.comments, url: url_for(news.event_url))
      end
      super
    end

    def message_posted(user, message)
      telegram_safely do
        Notifier.notify(user, :message_posted, project: message.project, actor: message.author,
                        title: message.subject, summary: message.content, url: url_for(message.event_url))
      end
      super
    end

    def document_added(user, document, author)
      telegram_safely do
        Notifier.notify(user, :document_added, project: document.project, actor: author,
                        title: document.title, summary: document.description, url: url_for(document.event_url))
      end
      super
    end

    def attachments_added(user, attachments)
      telegram_safely do
        container = attachments.first.container
        url =
          if container.is_a?(Document)
            url_for(controller: 'documents', action: 'show', id: container.id)
          else
            url_for(controller: 'files', action: 'index', project_id: container.project)
          end
        Notifier.notify(user, :attachments_added, project: container.project, actor: attachments.first.author,
                        title: container.to_s, summary: attachments.map(&:filename).join(', '), url: url)
      end
      super
    end

    private

    # Building a Telegram message must never stop the mail itself.
    def telegram_safely
      yield
    rescue StandardError => e
      Rails.logger.error "[redmine_telegram_notifications] #{e.class}: #{e.message}"
    end

    def telegram_notify_wiki(user, kind, wiki_content)
      page = wiki_content.page
      Notifier.notify(user, kind, project: page.project, actor: wiki_content.author, title: page.pretty_title,
                      summary: wiki_content.comments,
                      url: url_for(controller: 'wiki', action: 'show', project_id: page.project, id: page.title))
    end

    # Runs inside Mailer#process, so `l` already speaks the recipient's language.
    def telegram_journal_summary(journal)
      return journal.notes if journal.notes.present?

      if (detail = journal.details.detect { |d| d.property == 'attr' && d.prop_key == 'status_id' })
        from = IssueStatus.find_by(id: detail.old_value)
        to = IssueStatus.find_by(id: detail.value)
        return "#{l(:field_status)}: #{from} → #{to}"
      end
      if (detail = journal.details.detect { |d| d.property == 'attr' && d.prop_key == 'assigned_to_id' })
        return "#{l(:field_assigned_to)}: #{Principal.find_by(id: detail.value) || '-'}"
      end

      nil
    end

    # Redmine keeps the mentioned users only in memory on the saved record, and the mail job loads a
    # fresh copy, so the mention is found again here with Redmine's own parser.
    def telegram_mentioned?(record, user, old_text, new_text)
      return false unless record.respond_to?(:scan_for_mentioned_users, true)

      added = record.send(:scan_for_mentioned_users, new_text) - record.send(:scan_for_mentioned_users, old_text)
      added.any? { |login| login.casecmp?(user.login) }
    rescue StandardError
      false
    end

    def telegram_mentioned_in_journal?(journal, user)
      return true if telegram_mentioned?(journal, user, nil, journal.notes)

      detail = journal.details.detect { |d| d.property == 'attr' && d.prop_key == 'description' }
      detail.present? && telegram_mentioned?(journal.journalized, user, detail.old_value, detail.value)
    end
  end
end

Mailer.prepend RedmineTelegramNotifications::MailerPatch unless Mailer <= RedmineTelegramNotifications::MailerPatch

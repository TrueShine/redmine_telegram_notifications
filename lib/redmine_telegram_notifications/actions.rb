module RedmineTelegramNotifications
  # Changes made from Telegram, always as the linked Redmine user and with Redmine's own
  # permission and workflow checks. Each returns [ok, message].
  module Actions
    module_function

    def can_assign_to_self?(issue, user)
      issue.visible?(user) && issue.assigned_to_id != user.id &&
        issue.safe_attribute?('assigned_to_id', user) && issue.assignable_users.include?(user)
    rescue StandardError
      false
    end

    def allowed_statuses(issue, user)
      return [] unless issue.visible?(user) && issue.safe_attribute?('status_id', user)

      issue.new_statuses_allowed_to(user).reject { |s| s.id == issue.status_id }
    rescue StandardError
      []
    end

    def add_note(issue, user, text)
      return [false, t(:not_allowed)] unless issue.visible?(user) && issue.notes_addable?(user)

      text = text.to_s.strip
      return [false, t(:empty_note)] if text.empty?

      save_as(user, issue) { issue.init_journal(user, text) }
    end

    def assign_to_self(issue, user)
      return [false, t(:not_allowed)] unless can_assign_to_self?(issue, user)

      save_as(user, issue) do
        issue.init_journal(user)
        issue.safe_attributes = { 'assigned_to_id' => user.id.to_s }
      end
    end

    def change_status(issue, user, status_id)
      status = allowed_statuses(issue, user).detect { |s| s.id == status_id.to_i }
      return [false, t(:not_allowed)] unless status

      save_as(user, issue) do
        issue.init_journal(user)
        issue.safe_attributes = { 'status_id' => status.id.to_s }
      end
    end

    # Runs the change with User.current set, because Redmine's callbacks read it.
    def save_as(user, issue)
      previous = User.current
      User.current = user
      yield
      if issue.save
        [true, nil]
      else
        [false, issue.errors.full_messages.join(', ').presence || t(:save_failed)]
      end
    rescue ActiveRecord::StaleObjectError
      [false, t(:stale)]
    rescue StandardError => e
      Rails.logger.error "[redmine_telegram_notifications] action on issue ##{issue.id}: #{e.class}: #{e.message}"
      [false, t(:save_failed)]
    ensure
      User.current = previous
    end

    def t(key)
      ::I18n.t("telegram_notifications.actions.#{key}")
    end
  end
end

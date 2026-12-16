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

    def can_log_time?(issue, user)
      issue.visible?(user) && user.allowed_to?(:log_time, issue.project)
    rescue StandardError
      false
    end

    # Projects the user may create issues in, for the "new issue" project buttons.
    def addable_projects(user)
      Project.allowed_to(user, :add_issues).where(status: Project::STATUS_ACTIVE).sorted.to_a
    end

    # Returns [true, issue] or [false, message].
    def create_issue(user, project, subject, description = nil)
      return [false, t(:not_allowed)] unless project && user.allowed_to?(:add_issues, project)

      subject = subject.to_s.gsub(/\s+/, ' ').strip.truncate(255)
      return [false, t(:empty_subject)] if subject.empty?

      as_user(user) do
        issue = Issue.new(project: project, author: user)
        issue.tracker = issue.allowed_target_trackers(user).first
        return [false, t(:no_tracker)] unless issue.tracker

        issue.start_date ||= user.today if Setting.default_issue_start_date_to_creation_date?
        issue.safe_attributes = { 'subject' => subject, 'description' => description.to_s.strip.presence }
        next [true, issue] if issue.save

        [false, issue.errors.full_messages.join(', ').presence || t(:save_failed)]
      end
    end

    # Logs time on +issue+ for today in the user's time zone. +hours+ takes the forms Redmine's own
    # form does: 1.5, 1,5, 1:30, 1h30, 90m. Returns [true, time_entry] or [false, message].
    def log_time(issue, user, hours, comments = nil, date = nil)
      return [false, t(:not_allowed)] unless can_log_time?(issue, user)

      value = hours.to_s.to_hours
      return [false, t(:bad_hours)] unless value && value.positive?

      as_user(user) do
        entry = TimeEntry.new(project: issue.project, issue: issue, author: user, user: user)
        entry.safe_attributes = { 'hours' => value.to_s, 'comments' => comments.to_s.strip.truncate(1024),
                                  'activity_id' => default_activity_id(issue.project, user).to_s,
                                  'spent_on' => (date || user.today).to_s }
        next [true, entry] if entry.save

        [false, entry.errors.full_messages.join(', ').presence || t(:save_failed)]
      end
    end

    def default_activity_id(project, user)
      id = TimeEntryActivity.default_activity_id(user, project) if TimeEntryActivity.respond_to?(:default_activity_id)
      # With several activities and none marked default, Redmine's form makes you pick; here the
      # first one is used and the reply names it.
      id || (TimeEntryActivity.default(project) || project.activities.first)&.id
    end

    # A file sent from Telegram, in the shape Attachment#file= expects.
    class Upload < StringIO
      attr_reader :original_filename, :content_type

      def initialize(data, filename, content_type)
        super(data)
        @original_filename = filename
        @content_type = content_type
      end
    end

    # Adds a file to +issue+, with +caption+ as the note. Redmine's size and extension rules apply.
    def attach_file(issue, user, data, filename, content_type, caption = nil)
      return [false, t(:not_allowed)] unless issue.visible?(user) && issue.attachments_addable?(user)

      attachment = as_user(user) { Attachment.new(file: Upload.new(data, filename, content_type), author: user) }
      unless as_user(user) { attachment.save }
        return [false, attachment.errors.full_messages.join(', ').presence || t(:save_failed)]
      end

      save_as(user, issue) do
        issue.init_journal(user, caption.to_s.strip)
        issue.save_attachments({ '1' => { 'token' => attachment.token } }, user)
      end
    end

    # Watches the issue, or stops watching it. Returns [true, :watched | :unwatched] or [false, message].
    def toggle_watch(issue, user)
      return [false, t(:not_allowed)] unless issue.visible?(user)

      watching = !issue.watched_by?(user)
      as_user(user) { issue.set_watcher(user, watching) }
      [true, watching ? :watched : :unwatched]
    rescue StandardError => e
      Rails.logger.error "[redmine_telegram_notifications] watch issue ##{issue.id}: #{e.class}: #{e.message}"
      [false, t(:save_failed)]
    end

    def as_user(user)
      previous = User.current
      User.current = user
      yield
    ensure
      User.current = previous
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

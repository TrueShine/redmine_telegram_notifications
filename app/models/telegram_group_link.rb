require 'json'

# A Telegram group (or one topic of a forum group) that gets a project's issue notifications.
class TelegramGroupLink < ApplicationRecord
  belongs_to :project
  belongs_to :created_by, class_name: 'User', optional: true
  belongs_to :min_priority, class_name: 'IssuePriority', optional: true

  validates :chat_id, presence: true
  validates :project_id, presence: true, uniqueness: { scope: :chat_id }

  def self.removable_by?(user, link)
    user.admin? || user.allowed_to?(:edit_project, link.project)
  end

  # Trackers whose issues are posted; empty means all.
  def tracker_id_list
    list = JSON.parse(tracker_ids.to_s) rescue []
    list.is_a?(Array) ? list.map(&:to_i).select(&:positive?) : []
  end

  def tracker_id_list=(ids)
    list = Array(ids).map(&:to_i).select(&:positive?).uniq
    self.tracker_ids = list.empty? ? nil : list.to_json
  end

  def filtered?
    min_priority_id.present? || tracker_id_list.any?
  end

  # Whether +issue+ passes this group's filters.
  def matches?(issue)
    trackers = tracker_id_list
    return false if trackers.any? && !trackers.include?(issue.tracker_id)

    min = min_priority
    return true unless min

    issue.priority.present? && issue.priority.position >= min.position
  end

  def self.time_zone
    RedmineTelegramNotifications::Settings.default_time_zone
  end

  # The weekly report goes out on the configured day, in the three hours from the configured hour.
  def weekly_due?(time = Time.current)
    return false unless weekly_report?

    settings = RedmineTelegramNotifications::Settings
    now = time.in_time_zone(self.class.time_zone)
    return false unless now.wday == settings.weekly_wday
    return false if last_weekly_on == now.to_date

    now.hour >= settings.weekly_hour && now.hour < settings.weekly_hour + 3
  end

  def claim_weekly!(time = Time.current)
    today = time.in_time_zone(self.class.time_zone).to_date
    self.class.where(id: id).where('last_weekly_on IS NULL OR last_weekly_on <> ?', today)
        .update_all(last_weekly_on: today) == 1
  end

  def description_of_filters
    parts = []
    parts << "#{::I18n.t(:field_priority)} ≥ #{min_priority.name}" if min_priority
    if tracker_id_list.any?
      parts << Tracker.where(id: tracker_id_list).sorted.map(&:name).join(', ')
    end
    parts.join(' · ')
  end
end

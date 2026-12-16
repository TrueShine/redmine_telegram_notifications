require 'json'

# One Redmine user's Telegram chat. One chat per user and one user per chat.
class TelegramLink < ApplicationRecord
  # Groups of notification kinds a user can turn off one by one.
  KIND_GROUPS = {
    'issue_added' => %w[issue_added],
    'issue_updated' => %w[issue_updated],
    'issue_mentioned' => %w[issue_mentioned],
    'wiki' => %w[wiki_added wiki_updated],
    'news' => %w[news_added news_comment],
    'message_posted' => %w[message_posted],
    'files' => %w[document_added attachments_added]
  }.freeze

  DRAFT_LIFETIME = 1.hour

  belongs_to :user
  belongs_to :default_project, class_name: 'Project', optional: true

  validates :user_id, presence: true, uniqueness: true
  validates :chat_id, presence: true, uniqueness: true
  validates :quiet_start, :quiet_end, inclusion: { in: 0..23 }, allow_nil: true
  validates :digest_hour, inclusion: { in: 0..23 }

  # Links +user+ to the chat in +token+, replacing whatever either side was linked to before.
  # Returns [link, users_who_lost_this_chat].
  def self.connect!(user, token)
    transaction do
      displaced = where(chat_id: token.chat_id).where.not(user_id: user.id).to_a
      displaced.each(&:destroy)
      link = find_or_initialize_by(user_id: user.id)
      link.chat_id = token.chat_id
      link.telegram_username = token.telegram_username
      link.telegram_name = token.telegram_name
      link.enabled = true
      link.save!
      token.update_columns(used_at: Time.current)
      [link, displaced.map(&:user).compact]
    end
  end

  def telegram_label
    name = telegram_name.presence || telegram_username.presence || chat_id.to_s
    telegram_username.present? ? "#{name} (@#{telegram_username})" : name
  end

  # Kind groups (keys of KIND_GROUPS) the user turned off.
  def muted_groups
    list = JSON.parse(muted_kinds.to_s) rescue []
    list.is_a?(Array) ? list.map(&:to_s) & KIND_GROUPS.keys : []
  end

  def muted_groups=(groups)
    self.muted_kinds = (Array(groups).map(&:to_s) & KIND_GROUPS.keys).to_json
  end

  def wants?(kind)
    group = KIND_GROUPS.find { |_, kinds| kinds.include?(kind.to_s) }&.first
    group.nil? || !muted_groups.include?(group)
  end

  def time_zone
    user&.time_zone || RedmineTelegramNotifications::Settings.default_time_zone
  end

  def local_time(time = Time.current)
    time.in_time_zone(time_zone)
  end

  def quiet_hours?
    !quiet_start.nil? && !quiet_end.nil? && quiet_start != quiet_end
  end

  def quiet_now?(time = Time.current)
    return false unless quiet_hours?

    hour = local_time(time).hour
    if quiet_start < quiet_end
      hour >= quiet_start && hour < quiet_end
    else
      hour >= quiet_start || hour < quiet_end
    end
  end

  # The digest goes out in the first three hours from digest_hour, once a day.
  def digest_due?(time = Time.current)
    return false unless enabled? && digest_enabled?

    now = local_time(time)
    return false if digest_weekdays_only? && (now.saturday? || now.sunday?)
    return false if last_digest_on == now.to_date

    morning?(now)
  end

  # Marks today's digest as sent. Returns false when another process got there first.
  def claim_digest!(time = Time.current)
    claim_day!(:last_digest_on, time)
  end

  # "Due tomorrow" reminders are for users without the digest, which already lists those issues.
  # They go out at the same hour as the digest would.
  def due_reminder_due?(time = Time.current)
    return false unless enabled? && due_reminder_enabled? && !digest_enabled?

    now = local_time(time)
    last_due_reminder_on != now.to_date && morning?(now)
  end

  def claim_due_reminder!(time = Time.current)
    claim_day!(:last_due_reminder_on, time)
  end

  # Something sent to the bot that may become a new issue: { 'subject', 'description', 'file' }.
  def draft_hash
    h = JSON.parse(draft.to_s) rescue nil
    return nil unless h.is_a?(Hash) && h['at'].to_i > (Time.current - DRAFT_LIFETIME).to_i

    h
  end

  def store_draft!(hash)
    update_columns(draft: hash.merge('at' => Time.current.to_i).to_json)
  end

  def clear_draft!
    update_columns(draft: nil)
  end

  private

  def morning?(now)
    now.hour >= digest_hour && now.hour < digest_hour + 3
  end

  # Sets +column+ to today unless it already is. Returns false when another process got there first.
  def claim_day!(column, time)
    today = local_time(time).to_date
    claimed = self.class.where(id: id)
                        .where("#{column} IS NULL OR #{column} <> ?", today)
                        .update_all(column => today)
    claimed == 1
  end
end

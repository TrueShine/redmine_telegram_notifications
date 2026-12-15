require 'json'

# A message the bot sent about an issue.
class TelegramMessage < ApplicationRecord
  belongs_to :issue, optional: true

  MERGE_WINDOW = 2.minutes
  MERGE_MAX_AGE = 10.minutes
  MAX_LINES = 8

  def parts_hash
    h = JSON.parse(parts.to_s) rescue {}
    h.is_a?(Hash) ? h : {}
  end

  def line_list
    l = JSON.parse(lines.to_s) rescue []
    l.is_a?(Array) ? l : []
  end

  # The latest "issue updated" message in this chat that a new change to the same issue can join.
  def self.mergeable(chat_id, issue_id)
    where(chat_id: chat_id, issue_id: issue_id, kind: 'issue_updated')
      .where('updated_on > ? AND created_on > ?', MERGE_WINDOW.ago, MERGE_MAX_AGE.ago)
      .order(:id).last
  end

  def self.cleanup(older_than = 30.days)
    where('created_on < ?', older_than.ago).delete_all
  end
end

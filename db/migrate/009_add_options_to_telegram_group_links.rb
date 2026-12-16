class AddOptionsToTelegramGroupLinks < ActiveRecord::Migration[7.2]
  def change
    add_column :telegram_group_links, :message_thread_id, :bigint
    add_column :telegram_group_links, :weekly_report, :boolean, null: false, default: false
    add_column :telegram_group_links, :last_weekly_on, :date
    add_column :telegram_group_links, :min_priority_id, :integer
    add_column :telegram_group_links, :tracker_ids, :text
    add_column :telegram_link_tokens, :message_thread_id, :bigint
  end
end

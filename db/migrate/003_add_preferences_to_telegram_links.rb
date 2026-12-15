class AddPreferencesToTelegramLinks < ActiveRecord::Migration[7.2]
  def change
    add_column :telegram_links, :muted_kinds, :text
    add_column :telegram_links, :quiet_start, :integer
    add_column :telegram_links, :quiet_end, :integer
    add_column :telegram_links, :digest_enabled, :boolean, null: false, default: false
    add_column :telegram_links, :digest_hour, :integer, null: false, default: 8
    add_column :telegram_links, :digest_weekdays_only, :boolean, null: false, default: true
    add_column :telegram_links, :last_digest_on, :date
  end
end

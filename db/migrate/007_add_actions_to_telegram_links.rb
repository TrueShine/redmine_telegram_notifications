class AddActionsToTelegramLinks < ActiveRecord::Migration[7.2]
  def change
    add_column :telegram_links, :default_project_id, :integer
    add_column :telegram_links, :draft, :text
    add_column :telegram_links, :due_reminder_enabled, :boolean, null: false, default: true
    add_column :telegram_links, :last_due_reminder_on, :date
  end
end

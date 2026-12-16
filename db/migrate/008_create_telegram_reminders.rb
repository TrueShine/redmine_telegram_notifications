class CreateTelegramReminders < ActiveRecord::Migration[7.2]
  def change
    create_table :telegram_reminders do |t|
      t.bigint :chat_id, null: false
      t.integer :user_id, null: false
      t.integer :issue_id, null: false
      t.datetime :remind_at, null: false
      t.datetime :created_on, null: false
    end
    add_index :telegram_reminders, :remind_at
    add_index :telegram_reminders, :user_id
  end
end

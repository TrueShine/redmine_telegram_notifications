class CreateTelegramLinks < ActiveRecord::Migration[7.2]
  def change
    create_table :telegram_links do |t|
      t.integer :user_id, null: false
      t.bigint :chat_id, null: false
      t.string :telegram_username
      t.string :telegram_name
      t.boolean :enabled, null: false, default: true
      t.datetime :created_on, null: false
      t.datetime :updated_on, null: false
    end
    add_index :telegram_links, :user_id, unique: true
    add_index :telegram_links, :chat_id, unique: true
  end
end

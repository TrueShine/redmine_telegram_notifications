class CreateTelegramGroupLinks < ActiveRecord::Migration[7.2]
  def change
    create_table :telegram_group_links do |t|
      t.bigint :chat_id, null: false
      t.string :chat_title
      t.integer :project_id, null: false
      t.boolean :include_updates, null: false, default: false
      t.integer :created_by_id
      t.datetime :created_on, null: false
    end
    add_index :telegram_group_links, [:chat_id, :project_id], unique: true
    add_index :telegram_group_links, :project_id
  end
end

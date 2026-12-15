# Messages the bot sent about an issue, so a reply can become a note and quick
# successive changes can be merged into one message.
class CreateTelegramMessages < ActiveRecord::Migration[7.2]
  def change
    create_table :telegram_messages do |t|
      t.bigint :chat_id, null: false
      t.bigint :message_id, null: false
      t.integer :issue_id
      t.string :kind, limit: 30
      t.text :parts
      t.text :lines
      t.integer :count, null: false, default: 1
      t.datetime :created_on, null: false
      t.datetime :updated_on, null: false
    end
    add_index :telegram_messages, [:chat_id, :message_id], unique: true
    add_index :telegram_messages, [:chat_id, :issue_id, :updated_on]
    add_index :telegram_messages, :created_on
  end
end

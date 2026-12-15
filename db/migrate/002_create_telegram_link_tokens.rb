class CreateTelegramLinkTokens < ActiveRecord::Migration[7.2]
  def change
    create_table :telegram_link_tokens do |t|
      t.string :token_digest, limit: 64, null: false
      t.bigint :chat_id, null: false
      t.string :telegram_username
      t.string :telegram_name
      t.datetime :expires_at, null: false
      t.datetime :used_at
      t.datetime :created_on, null: false
    end
    add_index :telegram_link_tokens, :token_digest, unique: true
    add_index :telegram_link_tokens, :expires_at
  end
end

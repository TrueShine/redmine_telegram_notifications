class CreateTelegramFailures < ActiveRecord::Migration[7.2]
  def change
    create_table :telegram_failures do |t|
      t.bigint :chat_id
      t.string :error, limit: 500
      t.datetime :created_on, null: false
    end
    add_index :telegram_failures, :created_on
  end
end

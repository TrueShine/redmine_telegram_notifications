class AddChatTypeToTelegramLinkTokens < ActiveRecord::Migration[7.2]
  def change
    add_column :telegram_link_tokens, :chat_type, :string, limit: 20, null: false, default: 'private'
    add_column :telegram_link_tokens, :chat_title, :string
  end
end

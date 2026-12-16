class AddDigestOthersToTelegramLinks < ActiveRecord::Migration[7.2]
  def change
    add_column :telegram_links, :digest_include_others, :boolean, null: false, default: true
  end
end

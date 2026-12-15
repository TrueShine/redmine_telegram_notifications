module RedmineTelegramNotifications
  # Saving the plugin settings also points the bot at this Redmine. A blank token field keeps the
  # saved token, so the token never has to be shown in the page.
  module SettingsControllerPatch
    def plugin
      ours = request.post? && params[:id].to_s == 'redmine_telegram_notifications'
      old_token = Settings.bot_token if ours
      if ours
        params[:settings] ||= {}
        new_token = params[:settings][:bot_token].to_s.strip
        new_token = old_token if new_token.blank? && params[:settings][:clear_token] != '1'
        params[:settings][:bot_token] = new_token
        params[:settings][:bot_username] = Settings.bot_username
        params[:settings].delete(:clear_token)
      end

      super

      telegram_after_save(old_token) if ours && response.redirect?
    end

    private

    def telegram_after_save(old_token)
      token = Settings.bot_token
      Setup.remove!(old_token) if old_token.present? && old_token != token rescue nil
      if token.blank?
        store_bot_username('')
        return
      end

      username = Setup.run!(token)
      store_bot_username(username)
      flash[:notice] = l(:telegram_notifications_setup_done, bot: "@#{username}")
    rescue Client::Error => e
      flash[:error] = l(:telegram_notifications_setup_failed, error: e.message)
    end

    def store_bot_username(username)
      Setting.plugin_redmine_telegram_notifications = Settings.all.merge('bot_username' => username)
    end
  end
end

SettingsController.prepend RedmineTelegramNotifications::SettingsControllerPatch unless SettingsController <= RedmineTelegramNotifications::SettingsControllerPatch

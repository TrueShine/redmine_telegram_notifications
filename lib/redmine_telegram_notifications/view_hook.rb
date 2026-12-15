module RedmineTelegramNotifications
  # Adds a "Telegram" link next to the other links at the top of My account.
  class ViewHook < Redmine::Hook::ViewListener
    def view_my_account_contextual(context = {})
      return '' unless Settings.configured?

      view = context[:controller].view_context
      view.link_to(view.sprite_icon('message', ::I18n.t(:telegram_notifications_page_title)),
                   view.telegram_settings_path, class: 'icon icon-telegram')
    rescue StandardError
      ''
    end
  end
end

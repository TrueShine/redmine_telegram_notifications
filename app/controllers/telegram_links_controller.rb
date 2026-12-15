# The Redmine side of linking a Telegram chat, and the user's own Telegram page.
class TelegramLinksController < ApplicationController
  before_action :require_login
  before_action :find_token, only: [:new, :create]
  before_action :find_link, only: [:update, :destroy, :test]

  helper :telegram_links

  # GET /telegram/link?token=...: asks the user to confirm which Telegram account they are linking.
  def new
  end

  # POST /telegram/link
  def create
    previous_chat = User.current.telegram_link&.chat_id
    link, displaced = TelegramLink.connect!(User.current, @token)
    notify(link.chat_id, :linked_message, user: "#{User.current.name} (#{User.current.login})")
    if previous_chat && previous_chat != link.chat_id
      notify(previous_chat, :replaced_message, user: "#{User.current.name} (#{User.current.login})")
    end
    displaced.each do |other|
      Rails.logger.info "[redmine_telegram_notifications] chat moved from user ##{other.id} to ##{User.current.id}"
    end
    flash[:notice] = l(:telegram_notifications_linked)
    redirect_to telegram_settings_path
  end

  # GET /my/telegram
  def show
    @link = User.current.telegram_link
  end

  # PATCH /my/telegram: turns messages on or off.
  def update
    @link.update!(enabled: params[:enabled].to_s == '1')
    flash[:notice] = l(@link.enabled? ? :telegram_notifications_turned_on : :telegram_notifications_turned_off)
    redirect_to telegram_settings_path
  end

  # DELETE /my/telegram
  def destroy
    chat_id = @link.chat_id
    @link.destroy
    notify(chat_id, :unlinked_message)
    flash[:notice] = l(:telegram_notifications_unlinked)
    redirect_to telegram_settings_path
  end

  # POST /my/telegram/test
  def test
    RedmineTelegramNotifications::Client.send_message(@link.chat_id, bot_text(:test_message))
    flash[:notice] = l(:telegram_notifications_test_sent)
  rescue RedmineTelegramNotifications::Client::Error => e
    flash[:error] = l(:telegram_notifications_test_failed, error: e.message)
  ensure
    redirect_to telegram_settings_path
  end

  private

  def find_token
    @token = TelegramLinkToken.find_usable(params[:token])
    render :invalid, status: :not_found unless @token
  end

  def find_link
    @link = User.current.telegram_link
    redirect_to telegram_settings_path unless @link
  end

  def bot_text(key, **options)
    ::I18n.t("telegram_notifications.bot.#{key}",
             **options.transform_values { |v| RedmineTelegramNotifications::Message.h(v) })
  end

  # Confirmation messages are best effort: the page result is what counts.
  def notify(chat_id, key, **options)
    return unless RedmineTelegramNotifications::Settings.configured?

    TelegramDeliveryJob.perform_later(chat_id, bot_text(key, **options))
  rescue StandardError => e
    Rails.logger.error "[redmine_telegram_notifications] #{e.class}: #{e.message}"
  end
end

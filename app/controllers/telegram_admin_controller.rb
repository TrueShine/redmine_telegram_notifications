# Administration » Telegram: who is linked, which groups get what, recent delivery failures, and a
# notice to everyone.
class TelegramAdminController < ApplicationController
  layout 'admin'
  self.main_menu = false
  menu_item :telegram_notifications

  before_action :require_admin

  BROADCAST_MAX = 3000

  def index
    @links = TelegramLink.includes(:user).order(:id).to_a
    @groups = TelegramGroupLink.includes(:project, :min_priority).order(:id).to_a
    @failures = TelegramFailure.order(id: :desc).limit(50).to_a
  end

  # POST /admin/telegram/broadcast
  def broadcast
    text = params[:text].to_s.strip
    if text.empty? || text.length > BROADCAST_MAX
      flash[:error] = l(:telegram_notifications_broadcast_invalid, max: BROADCAST_MAX)
      return redirect_to(telegram_admin_path)
    end
    unless RedmineTelegramNotifications::Settings.configured?
      flash[:error] = l(:telegram_notifications_not_configured)
      return redirect_to(telegram_admin_path)
    end

    chats = TelegramLink.joins(:user).where(enabled: true, users: { status: User::STATUS_ACTIVE })
                        .includes(:user).map { |link| [link.chat_id, nil, link.user] }
    if params[:groups] == '1'
      chats += TelegramGroupLink.select(:chat_id, :message_thread_id).distinct
                                .map { |g| [g.chat_id, g.message_thread_id, nil] }
    end
    chats.uniq! { |chat_id, thread_id, _| [chat_id, thread_id] }
    chats.each do |chat_id, thread_id, user|
      ::I18n.with_locale(RedmineTelegramNotifications::Digest.locale_for(user)) do
        TelegramDeliveryJob.perform_later(chat_id, 'text' => broadcast_text(text), 'thread_id' => thread_id)
      end
    end
    flash[:notice] = l(:telegram_notifications_broadcast_sent, count: chats.size)
    redirect_to telegram_admin_path
  end

  # GET /admin/telegram/photo: the bot's current profile photo, for the admin page.
  def photo
    bytes = RedmineTelegramNotifications::Settings.configured? && RedmineTelegramNotifications::Client.profile_photo
    return head(:not_found) unless bytes

    expires_in 5.minutes, public: false
    send_data bytes, type: 'image/jpeg', disposition: 'inline'
  rescue RedmineTelegramNotifications::Client::Error
    head :not_found
  end

  # POST /admin/telegram/photo: sets the bot's profile photo from an uploaded image.
  def update_photo
    file = params[:photo]
    if !RedmineTelegramNotifications::Settings.configured?
      flash[:error] = l(:telegram_notifications_not_configured)
    elsif !file.respond_to?(:read)
      flash[:error] = l(:telegram_notifications_photo_invalid)
    elsif file.size > RedmineTelegramNotifications::BotPhoto::MAX_SIZE
      flash[:error] = l(:telegram_notifications_photo_too_big)
    else
      RedmineTelegramNotifications::BotPhoto.apply(file.read)
      flash[:notice] = l(:telegram_notifications_photo_updated)
    end
    redirect_to telegram_admin_path
  rescue RedmineTelegramNotifications::BotPhoto::Invalid => e
    flash[:error] = l(e.message_key)
    redirect_to telegram_admin_path
  rescue RedmineTelegramNotifications::Client::Error => e
    flash[:error] = l(:telegram_notifications_photo_failed, error: e.description.presence || e.message)
    redirect_to telegram_admin_path
  end

  private

  def broadcast_text(text)
    h = RedmineTelegramNotifications::Message.method(:h)
    "<b>#{h.(::I18n.t('telegram_notifications.bot.broadcast_title'))}</b>\n#{h.(text)}\n\n— #{h.(User.current.name)}"
  end
end

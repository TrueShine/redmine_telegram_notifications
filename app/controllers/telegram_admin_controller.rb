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

  private

  def broadcast_text(text)
    h = RedmineTelegramNotifications::Message.method(:h)
    "<b>#{h.(::I18n.t('telegram_notifications.bot.broadcast_title'))}</b>\n#{h.(text)}\n\n— #{h.(User.current.name)}"
  end
end

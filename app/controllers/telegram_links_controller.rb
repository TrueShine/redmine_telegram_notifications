# The Redmine side of linking a Telegram chat or group, and the user's own Telegram page.
class TelegramLinksController < ApplicationController
  before_action :require_login
  before_action :find_token, only: [:new, :create]
  before_action :find_group_token, only: [:group_new, :group_create]
  before_action :find_link, only: [:update, :destroy, :test, :digest]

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

  # GET /telegram/group_link?token=...: pick the project whose issues go to the group.
  def group_new
    @projects = linkable_projects
  end

  # POST /telegram/group_link
  def group_create
    project = linkable_projects.detect { |p| p.id == params[:project_id].to_i }
    unless project
      @projects = linkable_projects
      flash.now[:error] = l(:telegram_notifications_group_pick_project)
      render :group_new, status: :unprocessable_entity
      return
    end

    group = TelegramGroupLink.find_or_initialize_by(chat_id: @token.chat_id, project_id: project.id)
    group.chat_title = @token.chat_title
    group.include_updates = params[:include_updates] == '1'
    group.weekly_report = params[:weekly_report] == '1'
    group.min_priority_id = IssuePriority.active.find_by(id: params[:min_priority_id])&.id
    group.tracker_id_list = Tracker.where(id: Array(params[:tracker_ids])).pluck(:id)
    group.message_thread_id = @token.message_thread_id
    group.created_by ||= User.current
    group.save!
    @token.update_columns(used_at: Time.current)
    ::I18n.with_locale(RedmineTelegramNotifications::Digest.locale_for(nil)) do
      scope_key = group.include_updates? ? :group_with_updates : :group_new_only
      notify(group.chat_id, :group_linked_message, thread_id: group.message_thread_id,
                                                   project: project.name, user: User.current.name,
                                                   posts: ::I18n.t("telegram_notifications.bot.#{scope_key}"))
    end
    flash[:notice] = l(:telegram_notifications_group_linked, project: project.name)
    redirect_to telegram_settings_path
  end

  # GET /my/telegram
  def show
    @link = User.current.telegram_link
    @addable_projects = @link ? RedmineTelegramNotifications::Actions.addable_projects(User.current) : []
    @groups = TelegramGroupLink.includes(:project).order(:id).to_a
                               .select { |g| TelegramGroupLink.removable_by?(User.current, g) }
  end

  # PATCH /my/telegram: the on/off switch, or the preferences form.
  def update
    if params.key?(:enabled)
      @link.enabled = params[:enabled].to_s == '1'
      notice = @link.enabled? ? :telegram_notifications_turned_on : :telegram_notifications_turned_off
    else
      prefs = params[:telegram] || {}
      kinds = Array(prefs[:kinds]).map(&:to_s)
      @link.muted_groups = TelegramLink::KIND_GROUPS.keys - kinds
      @link.quiet_start = hour_param(prefs[:quiet_start])
      @link.quiet_end = hour_param(prefs[:quiet_end])
      @link.digest_enabled = prefs[:digest_enabled] == '1'
      @link.digest_hour = hour_param(prefs[:digest_hour]) || 8
      @link.digest_weekdays_only = prefs[:digest_weekdays_only] == '1'
      @link.digest_include_others = prefs[:digest_include_others] == '1'
      @link.due_reminder_enabled = prefs[:due_reminder_enabled] == '1'
      @link.default_project_id = RedmineTelegramNotifications::Actions.addable_projects(User.current)
                                                                      .detect { |p| p.id == prefs[:default_project_id].to_i }&.id
      notice = :notice_successful_update
    end
    if @link.save
      flash[:notice] = l(notice)
    else
      flash[:error] = @link.errors.full_messages.join(', ')
    end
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

  # POST /my/telegram/digest: sends today's digest now, to try it out.
  def digest
    sent = RedmineTelegramNotifications::Digest.deliver(@link)
    flash[:notice] = l(sent ? :telegram_notifications_digest_sent : :telegram_notifications_digest_empty)
    redirect_to telegram_settings_path
  end

  # DELETE /my/telegram/groups/:id
  def group_destroy
    group = TelegramGroupLink.find_by(id: params[:id])
    if group && TelegramGroupLink.removable_by?(User.current, group)
      group.destroy
      ::I18n.with_locale(RedmineTelegramNotifications::Digest.locale_for(nil)) do
        notify(group.chat_id, :group_unlinked, thread_id: group.message_thread_id, projects: group.project.name)
      end
      flash[:notice] = l(:telegram_notifications_group_removed)
    end
    redirect_to telegram_settings_path
  end

  private

  def find_token
    @token = TelegramLinkToken.find_usable(params[:token])
    render :invalid, status: :not_found unless @token
  end

  def find_group_token
    @token = TelegramLinkToken.find_usable(params[:token], chat_type: 'group')
    render :invalid, status: :not_found unless @token
  end

  def find_link
    @link = User.current.telegram_link
    redirect_to telegram_settings_path unless @link
  end

  # Projects whose settings the user may edit: only they may send a project's issues to a group.
  def linkable_projects
    scope = User.current.admin? ? Project.active : Project.allowed_to(User.current, :edit_project)
    scope.sorted.to_a
  end

  def hour_param(value)
    value.to_s =~ /\A\d{1,2}\z/ && value.to_i.between?(0, 23) ? value.to_i : nil
  end

  def bot_text(key, **options)
    ::I18n.t("telegram_notifications.bot.#{key}",
             **options.transform_values { |v| RedmineTelegramNotifications::Message.h(v) })
  end

  # Confirmation messages are best effort: the page result is what counts.
  def notify(chat_id, key, thread_id: nil, **options)
    return unless RedmineTelegramNotifications::Settings.configured?

    TelegramDeliveryJob.perform_later(chat_id, 'text' => bot_text(key, **options), 'thread_id' => thread_id)
  rescue StandardError => e
    Rails.logger.error "[redmine_telegram_notifications] #{e.class}: #{e.message}"
  end
end

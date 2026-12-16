require 'net/http'
require 'json'

module RedmineTelegramNotifications
  # A small Telegram Bot API client on Net::HTTP, so the plugin needs no gems.
  # Error messages never contain the request URL, because the URL holds the bot token.
  module Client
    API_HOST = 'api.telegram.org'.freeze

    class Error < StandardError
      attr_reader :code, :description, :parameters

      def initialize(code, description, parameters = nil)
        @code = code
        @description = description.to_s
        @parameters = parameters.is_a?(Hash) ? parameters : {}
        super("Telegram API error #{code}: #{description}")
      end

      def retry_after
        parameters['retry_after']
      end

      # Set when a group became a supergroup and got a new chat id.
      def migrate_to_chat_id
        parameters['migrate_to_chat_id']
      end
    end

    module_function

    # Calls a Bot API method and returns its result. Raises Client::Error when Telegram says no
    # or cannot be reached.
    def call(method, params = {}, token: Settings.bot_token)
      raise Error.new(0, 'bot token is not set') if token.blank?

      http = Net::HTTP.new(API_HOST, 443)
      http.use_ssl = true
      http.open_timeout = 5
      http.read_timeout = 15
      request = Net::HTTP::Post.new("/bot#{token}/#{method}", 'Content-Type' => 'application/json')
      request.body = params.to_json
      result_of(http.request(request))
    rescue Error
      raise
    rescue StandardError => e
      raise Error.new(0, e.class.name)
    end

    def result_of(response)
      body = JSON.parse(response.body.to_s) rescue {}
      unless body['ok']
        raise Error.new(body['error_code'] || response.code.to_i,
                        body['description'] || response.message,
                        body['parameters'])
      end

      body['result']
    end

    # Sets the bot's own profile photo from JPEG bytes. The JSON client cannot send files, so
    # this one posts multipart form data.
    def set_profile_photo(jpeg, token: Settings.bot_token)
      raise Error.new(0, 'bot token is not set') if token.blank?

      http = Net::HTTP.new(API_HOST, 443)
      http.use_ssl = true
      http.open_timeout = 5
      http.read_timeout = 60
      request = Net::HTTP::Post.new("/bot#{token}/setMyProfilePhoto")
      request.set_form([['photo', { type: 'static', photo: 'attach://pic' }.to_json],
                        ['pic', StringIO.new(jpeg), { filename: 'bot.jpg', content_type: 'image/jpeg' }]],
                       'multipart/form-data')
      result_of(http.request(request))
    rescue Error
      raise
    rescue StandardError => e
      raise Error.new(0, e.class.name)
    end

    # The bot's current profile photo as bytes, or nil when it has none.
    def profile_photo(token: Settings.bot_token)
      me = call('getMe', {}, token: token)
      photos = call('getUserProfilePhotos', { user_id: me['id'], limit: 1 }, token: token)
      largest = Array(photos['photos']).first&.last
      largest && download(largest['file_id'], token: token)
    end

    # Bots may download files up to this size.
    MAX_DOWNLOAD = 20.megabytes

    def send_message(chat_id, text, reply_markup: nil, silent: false, thread_id: nil)
      params = { chat_id: chat_id, text: text, parse_mode: 'HTML',
                 link_preview_options: { is_disabled: true } }
      params[:reply_markup] = reply_markup if reply_markup
      params[:disable_notification] = true if silent
      params[:message_thread_id] = thread_id if thread_id
      call('sendMessage', params)
    end

    # Downloads a file someone sent the bot. Returns its bytes. Raises Client::Error.
    def download(file_id, token: Settings.bot_token)
      file = call('getFile', { file_id: file_id }, token: token)
      path = file['file_path'].to_s
      raise Error.new(0, 'no file path') if path.empty?
      raise Error.new(413, 'file is too big') if file['file_size'].to_i > MAX_DOWNLOAD

      http = Net::HTTP.new(API_HOST, 443)
      http.use_ssl = true
      http.open_timeout = 5
      http.read_timeout = 60
      response = http.request(Net::HTTP::Get.new("/file/bot#{token}/#{path}"))
      raise Error.new(response.code.to_i, response.message) unless response.is_a?(Net::HTTPSuccess)

      response.body.to_s.b
    rescue Error
      raise
    rescue StandardError => e
      raise Error.new(0, e.class.name)
    end

    def edit_message(chat_id, message_id, text, reply_markup: nil)
      params = { chat_id: chat_id, message_id: message_id, text: text, parse_mode: 'HTML',
                 link_preview_options: { is_disabled: true } }
      params[:reply_markup] = reply_markup if reply_markup
      call('editMessageText', params)
    end

    def edit_markup(chat_id, message_id, reply_markup)
      call('editMessageReplyMarkup', { chat_id: chat_id, message_id: message_id, reply_markup: reply_markup })
    end
  end
end

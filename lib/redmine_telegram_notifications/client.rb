require 'net/http'
require 'json'

module RedmineTelegramNotifications
  # A small Telegram Bot API client on Net::HTTP, so the plugin needs no gems.
  # Error messages never contain the request URL, because the URL holds the bot token.
  module Client
    API_HOST = 'api.telegram.org'.freeze

    class Error < StandardError
      attr_reader :code, :retry_after

      def initialize(code, description, retry_after = nil)
        @code = code
        @retry_after = retry_after
        super("Telegram API error #{code}: #{description}")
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
      response = http.request(request)
      body = JSON.parse(response.body.to_s) rescue {}
      unless body['ok']
        raise Error.new(body['error_code'] || response.code.to_i,
                        body['description'] || response.message,
                        body.dig('parameters', 'retry_after'))
      end

      body['result']
    rescue Error
      raise
    rescue StandardError => e
      raise Error.new(0, e.class.name)
    end

    def send_message(chat_id, text, reply_markup: nil)
      params = { chat_id: chat_id, text: text, parse_mode: 'HTML',
                 link_preview_options: { is_disabled: true } }
      params[:reply_markup] = reply_markup if reply_markup
      call('sendMessage', params)
    end
  end
end

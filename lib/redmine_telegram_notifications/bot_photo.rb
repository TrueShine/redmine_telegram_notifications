require 'open3'
require 'tmpdir'

module RedmineTelegramNotifications
  # The bot's profile photo, set from an image an administrator uploads. The image is cut to a
  # centred square and saved as JPEG with ImageMagick, which Redmine already uses for thumbnails.
  module BotPhoto
    MAX_SIZE = 10.megabytes
    SIDE = 640

    # message_key names the error text in the locale files.
    class Invalid < StandardError
      attr_reader :message_key

      def initialize(message_key)
        @message_key = message_key
        super(message_key.to_s)
      end
    end

    module_function

    def apply(bytes)
      Client.set_profile_photo(prepare(bytes))
    end

    # Returns JPEG bytes ready for Telegram. Raises Invalid.
    def prepare(bytes)
      bytes = bytes.to_s.b
      raise Invalid, :telegram_notifications_photo_too_big if bytes.bytesize > MAX_SIZE

      kind = kind_of(bytes)
      raise Invalid, :telegram_notifications_photo_invalid unless kind
      return bytes if kind == 'jpeg' && !convert_available?
      raise Invalid, :telegram_notifications_photo_jpeg_only unless convert_available?

      squared(bytes, kind)
    end

    # Only JPEG and PNG, judged by their first bytes, so ImageMagick never reads other formats.
    def kind_of(bytes)
      if bytes.start_with?("\xFF\xD8\xFF".b) then 'jpeg'
      elsif bytes.start_with?("\x89PNG\r\n\x1A\n".b) then 'png'
      end
    end

    def convert_available?
      Redmine::Thumbnail.convert_available?
    end

    def squared(bytes, kind)
      Dir.mktmpdir('telegram-photo') do |dir|
        source = File.join(dir, "in.#{kind}")
        target = File.join(dir, 'out.jpg')
        File.binwrite(source, bytes)
        _output, status = Open3.capture2e(Redmine::Thumbnail::CONVERT_BIN, "#{kind}:#{source}[0]", '-auto-orient',
                                          '-resize', "#{SIDE}x#{SIDE}^", '-gravity', 'center',
                                          '-extent', "#{SIDE}x#{SIDE}", '-background', 'white', '-flatten',
                                          '-strip', '-quality', '92', "jpeg:#{target}")
        raise Invalid, :telegram_notifications_photo_invalid unless status.success? && File.size?(target)

        File.binread(target)
      end
    end
  end
end

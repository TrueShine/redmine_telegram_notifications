# Redmine Telegram Notifications

Sends each Redmine user the notifications they would get by email to their own Telegram chat.

- **Same recipients as email.** The plugin hooks Redmine's per-recipient mail builders, so who gets a message follows the admin's notified events and each user's own mail settings. Your own changes are skipped.
- **Linking starts in Telegram.** A user opens the bot and presses Start. The bot sends a one-time "Verify with Redmine" button. The user logs in to Redmine and confirms, and the chat is linked to their account.
- **Users control it.** Notifications can be turned off and on and the chat unlinked, both from *My account → Telegram* and with bot commands (`/off`, `/on`, `/stop`, `/status`).
- **No gems, no extra process.** It uses Ruby's `Net::HTTP` and a webhook served by Redmine itself.

Works on Redmine 6.0 and 7.0. It runs alongside [redmine_web_notifications](https://github.com/IrumAcademy/redmine_web_notifications) but does not need it.

## What gets sent

| Event | Label (en / ko) |
|---|---|
| New issue | New issue / 새 일감 |
| Issue update (notes, status, assignee…) | Issue updated / 일감 수정 |
| You are @mentioned | Mention / 멘션 |
| Wiki page added / updated | New wiki page, Wiki updated / 새 위키 페이지, 위키 수정 |
| News, news comment | New news, News comment / 새 뉴스, 뉴스 댓글 |
| Forum message | Forum message / 게시판 글 |
| Document, files added | New document, New files / 새 문서, 새 파일 |

A message looks like this, in the recipient's Redmine language:

```
[Website] Issue updated
Bug #123: Login fails
Jane Doe: Status: New → In Progress
https://redmine.example.com/issues/123#change-456
```

Account mails (password reset, activation, security notices) are never sent to Telegram.

## Install

1. Create a bot with [@BotFather](https://t.me/BotFather) (`/newbot`) and copy its token. Use one bot per Redmine.
2. Install the plugin:

   ```sh
   cd /path/to/redmine/plugins
   git clone https://github.com/TrueShine/redmine_telegram_notifications.git
   cd ..
   bundle exec rake redmine:plugins:migrate RAILS_ENV=production
   ```

   Restart Redmine. With the official Docker image and `REDMINE_PLUGINS_MIGRATE=1`, restarting the container runs the migration.
3. Make sure **Administration → Settings → General → Host name and path** and **Protocol** are correct. The bot builds links and its webhook URL from them, and Telegram only calls HTTPS webhooks.
4. Open **Administration → Plugins → Redmine Telegram Notifications → Configure**, paste the bot token and save. Saving checks the token, registers the webhook (`https://<your redmine>/telegram/webhook`) with a secret, and sets the bot's command menu. The page then shows the bot's name and the webhook status.

Users find a **Telegram** link at the top of *My account* that explains how to link.

## How it works

- Telegram calls `POST /telegram/webhook`. Calls without the right `X-Telegram-Bot-Api-Secret-Token` header get 403. The secret is derived from the bot token and Redmine's `secret_key_base`. Only private chats are handled.
- `/start` from an unlinked chat creates a one-time token. The token expires after 10 minutes and only its SHA-256 digest is stored. The bot sends it as a button to `/telegram/link?token=…`. That page requires login and asks the user to confirm which Telegram account they are linking. The confirmation step stops someone from sending you their own bot link to capture your notifications.
- One Redmine account has one chat, and one chat has one account. Linking again replaces the old link, and the old chat is told.
- Messages are sent from an ActiveJob, so a slow or broken Telegram never holds up email. If Telegram answers 403 (the bot was blocked), the link is removed. On 429 the job waits and retries once. Other errors are logged and dropped. Nothing in this plugin can make a mail or a save fail.
- Message contents (issue subjects, note excerpts) pass through Telegram's servers.

## Uninstall

```sh
bundle exec rake redmine:plugins:migrate NAME=redmine_telegram_notifications VERSION=0 RAILS_ENV=production
rm -rf plugins/redmine_telegram_notifications
```

Delete the webhook first by clearing the token in the plugin settings ("Remove token").

## License

MIT

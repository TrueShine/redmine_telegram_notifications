# Redmine Telegram Notifications

[![Redmine](https://img.shields.io/badge/Redmine-6.0%20%7C%207.0-B32024?logo=redmine&logoColor=white)](https://www.redmine.org/)
[![Ruby](https://img.shields.io/badge/Ruby-3.2%2B-CC342D?logo=ruby&logoColor=white)](https://www.ruby-lang.org/)
[![Telegram Bot API](https://img.shields.io/badge/Telegram-Bot%20API-26A5E4?logo=telegram&logoColor=white)](https://core.telegram.org/bots/api)
[![Version](https://img.shields.io/badge/version-0.1.0-blue)](init.rb)
[![License: MIT](https://img.shields.io/github/license/TrueShine/redmine_telegram_notifications)](LICENSE)

**English** | [한국어](#한국어)

Sends each Redmine user the notifications they would get by email to their own Telegram chat.

- **Same recipients as email.** The plugin hooks Redmine's per-recipient mail builders, so who gets a message follows the admin's notified events and each user's own mail settings. Your own changes are skipped.
- **Linking starts in Telegram.** A user opens the bot and presses Start. The bot sends a one-time "Verify with Redmine" button. The user logs in to Redmine and confirms, and the chat is linked to their account.
- **Users control it.** Notifications can be turned off and on and the chat unlinked, both from *My account → Telegram* and with bot commands (`/off`, `/on`, `/stop`, `/status`).
- **No gems, no extra process.** It uses Ruby's `Net::HTTP` and a webhook served by Redmine itself.

It runs alongside [redmine_web_notifications](https://github.com/IrumAcademy/redmine_web_notifications) but does not need it.

## Compatibility

| Redmine | Ruby | Rails | Status |
|---|---|---|---|
| 7.0 | 4.0 | 8.1 | Tested on 7.0.3 (Ruby 4.0.9), runs in production |
| 6.0 | 3.2 – 3.4 | 7.2 | Tested on 6.0.13 (Ruby 3.3) |
| 5.x and older | | | Not supported (`requires_redmine 6.0`) |

Tested with PostgreSQL. The migrations are plain Rails migrations, so MySQL and SQLite should work too. The server must be able to reach `api.telegram.org` over HTTPS, and Telegram must be able to reach your Redmine over HTTPS.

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

---

## 한국어

[English](#redmine-telegram-notifications) | **한국어**

레드마인 사용자 각자에게, 이메일로 받을 알림을 본인 텔레그램으로도 보내 주는 플러그인입니다.

- **받는 사람은 이메일과 같습니다.** 레드마인이 사람마다 메일을 만드는 지점에 붙어 있습니다. 그래서 관리자의 알림 이벤트 설정과 각 사용자의 메일 알림 설정을 그대로 따릅니다. 본인이 한 변경은 보내지 않습니다.
- **연결은 텔레그램에서 시작합니다.** 봇을 열고 "시작"을 누르면 봇이 한 번만 쓸 수 있는 **레드마인 인증** 버튼을 보냅니다. 버튼을 누르고 레드마인에 로그인한 뒤 "연결"을 누르면 끝납니다.
- **사용자가 직접 관리합니다.** 알림 끄기/켜기와 연결 끊기를 *내 계정 → 텔레그램* 페이지와 봇 명령(`/off`, `/on`, `/stop`, `/status`)으로 할 수 있습니다.
- **gem도 별도 서버도 필요 없습니다.** Ruby 기본 `Net::HTTP`와 레드마인이 직접 받는 웹훅만 씁니다.

[redmine_web_notifications](https://github.com/IrumAcademy/redmine_web_notifications)(알림 벨)와 함께 쓸 수 있지만 그 플러그인이 없어도 동작합니다.

### 지원 버전

| Redmine | Ruby | Rails | 상태 |
|---|---|---|---|
| 7.0 | 4.0 | 8.1 | 7.0.3 (Ruby 4.0.9)에서 테스트, 운영 중 |
| 6.0 | 3.2 – 3.4 | 7.2 | 6.0.13 (Ruby 3.3)에서 테스트 |
| 5.x 이하 | | | 지원하지 않음 (`requires_redmine 6.0`) |

PostgreSQL에서 테스트했습니다. 마이그레이션은 일반 Rails 마이그레이션이라 MySQL과 SQLite에서도 동작할 것으로 봅니다. 서버에서 `api.telegram.org`로 HTTPS 연결이 되어야 하고, 텔레그램이 레드마인에 HTTPS로 접속할 수 있어야 합니다.

### 보내는 알림

| 이벤트 | 표시 |
|---|---|
| 새 일감 | 새 일감 |
| 일감 수정 (댓글, 상태, 담당자 등) | 일감 수정 |
| 나를 @멘션 | 멘션 |
| 위키 페이지 추가/수정 | 새 위키 페이지, 위키 수정 |
| 뉴스, 뉴스 댓글 | 새 뉴스, 뉴스 댓글 |
| 게시판 글 | 게시판 글 |
| 문서, 파일 추가 | 새 문서, 새 파일 |

메시지는 받는 사람의 레드마인 언어로 이렇게 옵니다.

```
[웹사이트] 일감 수정
결함 #123: 로그인 오류
홍길동: 상태: 신규 → 진행
https://redmine.example.com/issues/123#change-456
```

비밀번호 재설정, 계정 활성화, 보안 알림 같은 계정 관련 메일은 텔레그램으로 보내지 않습니다.

### 설치

1. 텔레그램 [@BotFather](https://t.me/BotFather)에서 `/newbot`으로 봇을 만들고 토큰을 복사합니다. 레드마인 하나에 봇 하나를 씁니다.
2. 플러그인을 설치합니다.

   ```sh
   cd /path/to/redmine/plugins
   git clone https://github.com/TrueShine/redmine_telegram_notifications.git
   cd ..
   bundle exec rake redmine:plugins:migrate RAILS_ENV=production
   ```

   레드마인을 재시작합니다. 공식 Docker 이미지에서 `REDMINE_PLUGINS_MIGRATE=1`을 쓰면 컨테이너를 재시작할 때 마이그레이션이 실행됩니다.
3. **관리 → 설정 → 일반**의 **호스트 이름과 경로**, **프로토콜**이 맞는지 확인합니다. 봇이 보내는 링크와 웹훅 주소를 여기서 만들고, 텔레그램은 HTTPS 웹훅만 호출합니다.
4. **관리 → 플러그인 → Redmine Telegram Notifications → 설정**에 봇 토큰을 붙여 넣고 저장합니다. 저장하면 토큰을 확인하고, 웹훅(`https://<레드마인>/telegram/webhook`)을 secret과 함께 등록하고, 봇 명령 메뉴를 설정합니다. 설정 화면에 봇 이름과 웹훅 상태가 표시됩니다.

사용자는 *내 계정* 상단의 **텔레그램** 링크에서 연결 방법을 볼 수 있습니다.

### 동작 방식

- 텔레그램은 `POST /telegram/webhook`을 호출합니다. `X-Telegram-Bot-Api-Secret-Token` 헤더가 맞지 않으면 403을 돌려줍니다. secret은 봇 토큰과 레드마인 `secret_key_base`로 만듭니다. 1:1 개인 채팅만 처리합니다.
- 연결되지 않은 채팅에서 `/start`를 보내면 일회용 토큰을 만듭니다(10분 유효, DB에는 SHA-256 값만 저장). 봇은 이 토큰을 `/telegram/link?token=…` 버튼으로 보냅니다. 이 페이지는 로그인이 필요하고, 어떤 텔레그램 계정을 연결하는지 확인을 받습니다. 확인 단계는 남이 보낸 인증 링크를 눌러 내 알림이 남의 텔레그램으로 가는 일을 막습니다.
- 레드마인 계정 하나에 채팅 하나, 채팅 하나에 계정 하나입니다. 다시 연결하면 이전 연결을 대체하고, 이전 채팅에 그 사실을 알립니다.
- 메시지는 ActiveJob으로 보내기 때문에 텔레그램이 느리거나 장애여도 이메일이 늦어지지 않습니다.
  - 텔레그램이 403을 돌려주면(봇 차단) 연결을 지웁니다.
  - 429면 잠시 기다렸다 한 번 다시 보냅니다.
  - 그 밖의 오류는 로그만 남기고 버립니다.
  - 이 플러그인 때문에 메일 발송이나 저장이 실패하는 일은 없습니다.
- 메시지 내용(일감 제목, 댓글 요약)은 텔레그램 서버를 거칩니다.

### 제거

```sh
bundle exec rake redmine:plugins:migrate NAME=redmine_telegram_notifications VERSION=0 RAILS_ENV=production
rm -rf plugins/redmine_telegram_notifications
```

먼저 플러그인 설정에서 "토큰 삭제"를 체크하고 저장해 웹훅을 해제하세요.

### 라이선스

MIT

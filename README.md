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
[ Open in Redmine ]
```

The link is a button under the message that opens the issue at the right note. If Telegram refuses the button URL, the message is sent again with the link in the text.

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

## Installing with an AI assistant

Copy the prompt below into an AI coding assistant (Claude Code, Codex and so on) that can run commands on your Redmine server.

```text
Install the "Redmine Telegram Notifications" plugin on this server's Redmine.

Repository: https://github.com/TrueShine/redmine_telegram_notifications

Steps:
1. Find out how Redmine is installed: directly (a Redmine folder with a plugins/ directory) or with Docker
   (the official redmine image and a docker-compose.yml). If unsure, ask me.
   Check that Redmine is 6.0 or later.
2. Check what the plugin needs from the network:
   - The Redmine server (or container) can reach https://api.telegram.org.
   - Redmine is reachable from the internet over HTTPS (Telegram only calls HTTPS webhooks).
   - Administration → Settings → General → "Host name and path" and "Protocol" are the public
     address and https. If not, tell me before going on.
3. Back up the database before changing anything (for PostgreSQL: pg_dump -Fc; for MySQL: mysqldump),
   and back up the compose file if you will edit it.
4. Clone the repository into the plugins folder as plugins/redmine_telegram_notifications.
   For Docker, use the folder that is mounted at /usr/src/redmine/plugins. If plugins are not mounted,
   add a mount for the plugin folder to the redmine service.
5. Read init.rb, app/ and lib/ and check that the plugin adds no gems and talks only to api.telegram.org.
6. Run the plugin migration: bundle exec rake redmine:plugins:migrate RAILS_ENV=production
   (for Docker: set REDMINE_PLUGINS_MIGRATE=1 on the redmine service, or run the command in the container).
7. Restart only Redmine (for Docker: docker compose up -d <redmine service>). Leave other services alone.
8. Check the logs for errors and that Administration → Plugins lists "Redmine Telegram Notifications".
   Check that POST https://<redmine>/telegram/webhook without a secret answers 403 (that means the route works).
9. Do not ask me for the bot token. Tell me to:
   - create a bot with @BotFather (/newbot) and copy the token,
   - paste it in Administration → Plugins → Redmine Telegram Notifications → Configure and save.
   Saving registers the webhook; the settings page then shows the bot name and "Webhook: Connected".
10. Tell me how users link their account (open the bot, press Start, press "Verify with Redmine",
    log in, press Link), where they manage it (My account → Telegram), and how to uninstall
    (clear the token in the settings, migrate NAME=redmine_telegram_notifications VERSION=0,
    remove the folder, restart).
```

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
[ 레드마인에서 열기 ]
```

링크는 메시지 아래 버튼으로 붙고, 누르면 해당 일감의 그 댓글 위치가 열립니다. 텔레그램이 버튼 주소를 받아 주지 않으면 주소를 본문에 넣어 다시 보냅니다.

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

### AI에게 설치 맡기기

아래 프롬프트를 레드마인 서버에서 명령을 실행할 수 있는 AI 코딩 도구(Claude Code, Codex 등)에 그대로 붙여 넣으세요.

```text
이 서버의 레드마인에 "Redmine Telegram Notifications" 플러그인을 설치해 줘.

저장소: https://github.com/TrueShine/redmine_telegram_notifications

순서:
1. 레드마인이 어떻게 설치되어 있는지 확인해 줘. 직접 설치(plugins/ 폴더가 있는 레드마인 폴더)인지,
   Docker(공식 redmine 이미지와 docker-compose.yml)인지. 잘 모르겠으면 나에게 물어봐.
   레드마인이 6.0 이상인지 확인해 줘.
2. 플러그인에 필요한 네트워크 조건을 확인해 줘.
   - 레드마인 서버(또는 컨테이너)에서 https://api.telegram.org 에 접속할 수 있어야 한다.
   - 레드마인이 인터넷에서 HTTPS로 열려 있어야 한다(텔레그램은 HTTPS 웹훅만 호출한다).
   - 관리 → 설정 → 일반의 "호스트 이름과 경로"와 "프로토콜"이 공개 주소와 https 여야 한다.
     아니면 진행하기 전에 알려 줘.
3. 바꾸기 전에 DB를 백업해 줘(PostgreSQL은 pg_dump -Fc, MySQL은 mysqldump).
   compose 파일을 고친다면 그것도 백업해 줘.
4. 저장소를 plugins/redmine_telegram_notifications 로 clone 해 줘.
   Docker라면 /usr/src/redmine/plugins 에 마운트된 폴더를 쓰고, 플러그인 폴더가 마운트되어 있지 않으면
   redmine 서비스에 마운트를 추가해 줘.
5. init.rb, app/, lib/ 를 읽고 gem을 추가하지 않는지, api.telegram.org 외에는 외부로 통신하지 않는지 확인해 줘.
6. 플러그인 마이그레이션을 실행해 줘: bundle exec rake redmine:plugins:migrate RAILS_ENV=production
   (Docker는 redmine 서비스에 REDMINE_PLUGINS_MIGRATE=1 을 넣거나 컨테이너 안에서 이 명령을 실행).
7. 레드마인만 재시작해 줘(Docker는 docker compose up -d <redmine 서비스>). 다른 서비스는 건드리지 마.
8. 로그에 오류가 없는지, 관리 → 플러그인에 "Redmine Telegram Notifications"가 보이는지 확인해 줘.
   secret 없이 POST https://<레드마인>/telegram/webhook 을 보냈을 때 403이 나오면 경로가 살아 있는 것이다.
9. 봇 토큰은 나에게 묻지 마. 대신 이렇게 안내해 줘.
   - 텔레그램 @BotFather 에서 /newbot 으로 봇을 만들고 토큰을 복사한다.
   - 관리 → 플러그인 → Redmine Telegram Notifications → 설정에 붙여 넣고 저장한다.
   저장하면 웹훅이 등록되고, 설정 화면에 봇 이름과 "웹훅: 연결됨"이 표시된다.
10. 사용자가 계정을 연결하는 방법(봇 열기 → 시작 → "레드마인 인증" → 로그인 → 연결),
    관리하는 곳(내 계정 → 텔레그램), 제거 방법(설정에서 토큰 삭제 → migrate NAME=redmine_telegram_notifications
    VERSION=0 → 폴더 삭제 → 재시작)을 알려 줘.
```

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

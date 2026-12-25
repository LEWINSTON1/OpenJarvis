# Personal assistant (J.A.R.V.I.S. layer)

The assistant layer lives in `src/openjarvis/assistant/` and plugs into
`jarvis chat` (text and `--voice`). It does not replace the model: everyday
commands are recognised by a deterministic parser and executed directly;
everything else still goes to the language model.

```
speech → text → CommandRouter.handle()
                 ├─ command recognised → permission check → action → action_log → reply
                 └─ not a command      → language model (unchanged)
```

## Stage 0 — foundation

| Module | Purpose |
|---|---|
| `assistant/db.py` | `~/.openjarvis/assistant.db` (SQLite, WAL, numbered migrations) |
| `assistant/actions.py` | permission levels, confirmations, action log |
| `assistant/intents.py` | Russian/English command parser |
| `assistant/router.py` | maps commands to actions and spoken replies |
| `cli/assistant_cmd.py` | `jarvis assistant …` for testing and maintenance |

### Permission levels

| Level | Behaviour | Examples |
|---|---|---|
| `safe` | runs immediately | open an app or site, volume, media keys, lock |
| `confirm` | asks "да / нет / всегда"; "всегда" is remembered per action and target | close an app, open a file, sleep |
| `dangerous` | asks every time; "всегда" counts as a single yes | shut down, restart, delete a file, force-close, run an `.exe` |

Remembered answers: `jarvis assistant permissions` (`--reset` to forget all).
Every attempt — including refusals and failures — is in
`jarvis assistant log`.

There is no "run any command" action. Only the fixed operations in
`assistant/system.py` exist; the model never gets shell access through this
layer.

## Stage 1 — computer control

### Programs and games

Discovery (`assistant/apps.py`), cached in the `apps` table and refreshed
daily or with "обнови список программ" / `jarvis assistant apps --refresh`:

* `Get-StartApps` — every Start-menu entry with its AppID (desktop apps,
  Microsoft Store apps such as Яндекс Музыка, Steam game links);
* Start-menu shortcut targets — the `.exe` used to find running processes;
* Steam (`libraryfolders.vdf`, `appmanifest_*.acf`) and Epic Games manifests.

Launching uses the discovered target (`shell:AppsFolder\<AppID>`, a
`steam://` / `com.epicgames.launcher://` URI, or a path). Closing finds the
app's processes by executable name, install folder or Store package, and
asks them to close like the window's X button (`taskkill` without `/F`).
"закрой принудительно …" kills them (dangerous level). System processes and
the terminal running Jarvis are never touched.

Spoken names: built-in aliases (`кс`, `гта 5`, `дискорд`, `стим`,
`яндекс музыку`, …), Russian case endings ("запусти контру", "закрой
дискорда"), and your own aliases:

```
запомни что кска это Counter-Strike 2
jarvis assistant alias add кска "Counter-Strike 2"
jarvis assistant alias list
```

### Commands

| Say | Does |
|---|---|
| открой / запусти / включи *программу, игру или сайт* | launch (games through their launcher) |
| закрой *X* / закрой принудительно *X* | close (asks) / kill (asks every time) |
| установи *игру* | opens Steam's install dialog (you confirm in Steam); otherwise Epic |
| какие у меня игры | list installed games |
| открой ютуб / vk.com / *свой сайт* | open a website (http/https only) |
| найди на ютубе *…* / загугли *…* / найди в яндексе *…* | web search |
| громкость 30 / громче / тише на 20 / выключи звук | master volume (Core Audio) |
| пауза / продолжи / следующий трек / предыдущий трек | media keys — work with Яндекс Музыка, YouTube in a browser, most players |
| открой загрузки / документы / рабочий стол / папку музыка | known folders (OneDrive redirection respected) |
| создай папку *имя* [на рабочем столе / в документах …] | new folder |
| найди файл *имя* → открой первый | search **file names** in your user folders (contents are never read) |
| удали файл *имя* | moves to the Recycle Bin, asks every time |
| заблокируй компьютер / спящий режим | lock / sleep (sleep asks) |
| выключи / перезагрузи компьютер, отмени выключение | 60-second delayed shutdown, cancellable |
| который час / какое сегодня число | time and date |
| история команд | last actions |

English equivalents ("open steam", "volume 30", "next track") work too; an
English "open …" that matches no program is passed to the model.

### Testing without a microphone

```
uv run jarvis assistant do открой стим
uv run jarvis assistant apps --games
uv run jarvis assistant log
```

### Configuration

```toml
[assistant]
enabled = true          # false = every phrase goes to the model
db_path = ""            # default ~/.openjarvis/assistant.db
timezone = "Asia/Yerevan"
```

Windows extras: `uv sync --extra desktop --extra assistant` (adds `pycaw`
for exact volume and `send2trash` for the Recycle Bin). Without `pycaw` the
volume falls back to the volume keys.

## Understanding free phrasing

Phrases go through `assistant.pipeline`:

1. `intents.split_commands` splits "открой стим и сделай потише" into separate
   commands. It splits only where the next piece starts with an action word.
2. Each piece goes to the rule-based router.
3. If no rule matched, or a rule matched but named no known program, the local
   model (`assistant.interpreter`) rewrites the piece into canonical commands.
   Each one must pass the same strict parser, so the model never runs anything
   itself.

The chat's system prompt tells the model not to claim it cannot control the
computer. When voice chat starts, the model is warmed up in the background.

## Speech recognition on the GPU

Install the CUDA runtime with `uv sync --extra speech-gpu`, then set:

```toml
[speech]
model = "large-v3-turbo"
device = "cuda"
compute_type = "float16"
```

The backend registers the pip-installed NVIDIA DLL folders on Windows. If
cuBLAS or cuDNN cannot be loaded, it falls back to the CPU (`int8`).

## Music and media

- "включи музыку": resumes Яндекс Музыка through Windows media sessions
  (SMTC). If the app is closed, Jarvis launches it and presses play once the
  app is ready.
- "включи на ютубе X" opens the top video. "найди на ютубе X" opens the
  search results.
- "что сейчас играет" names the current track.

Needs the `winrt-Windows.Media.Control` packages from `--extra assistant`.
Without them, Jarvis falls back to the media keys.

## Stage 2 — personal memory

Stored in the same `assistant.db` (schema v2), so it survives restarts. Dates
are stored in UTC and spoken in `assistant.timezone` (default
`Asia/Yerevan`).

| Say | Result |
|---|---|
| «напомни завтра в 9 вечера позвонить маме» | reminder |
| «напомни через полчаса выключить духовку» | reminder |
| «напомни каждый понедельник в 10 планерка» | weekly reminder |
| «напомни за час до этого, завтра в 15 встреча» | reminder with advance notice |
| «у Ани день рождения 1 января» | birthday, yearly, reminded the day before |
| «добавь задачу купить хлеб» | task |
| «добавь событие стоматолог в пятницу в 15» | event |
| «что у меня сегодня / завтра / на неделе» | agenda |
| «какие у меня задачи», «мои напоминания», «ближайшие дни рождения» | lists |
| «я сделал купить хлеб» | marks the task done |
| «перенеси стоматолог на понедельник в 10» | moves an item |
| «отмени напоминание про маму» | cancels an item |
| «удали задачу …», «забудь …» | deletes, **after confirmation** |
| «запомни что я люблю рок» | note |
| «запомни что мой любимый напиток это чай» | preference (when "чай" is not a program) |
| «что ты знаешь обо мне», «что ты знаешь про …» | search notes and preferences |

The date parser (`assistant.when`) understands:
- сегодня, завтра, послезавтра;
- в пятницу, на понедельник;
- 25 декабря, 25.12, 1 января 2027;
- в 9, в 9:30, в 9 вечера, в полдень, утром, вечером;
- через 10 минут, через полчаса, через 2 часа;
- каждый день, каждый понедельник, каждое 5 число, каждый месяц, каждый год;
- за час, за день (advance notice).

The command history is the action log (`jarvis assistant log`).

CLI:

```bash
jarvis assistant memory list [--kind task] [--all]
jarvis assistant memory add reminder завтра в 9 позвонить маме
jarvis assistant memory done 3
jarvis assistant memory delete 3
jarvis assistant memory search мама
jarvis assistant memory prefs [--set KEY VALUE] [--delete KEY]
```

### Artists and songs in Яндекс Музыка

"включи через яндекс музыку макана", "включи макана в яндекс музыке",
"поставь песню asphalt 8", "включи трек numb linkin park".

Jarvis looks the phrase up with Yandex Music's public search
(`api.music.yandex.net`, no sign-in needed). For an artist, it takes the
artist's most popular track. It then opens
`yandexmusic://album/<id>/track/<id>` in the desktop app. If the app loads
that track on pause, Jarvis presses play, but only when the loaded track is
the requested one. Without the desktop app, the track opens in the browser on
music.yandex.ru. Music never falls back to YouTube.

## Stage 3 — scheduler, startup summary, Google Calendar

While `jarvis chat` runs, a background thread checks every 20 seconds
(`assistant.scheduler`). It announces:

- reminders, events and task deadlines at their time;
- advance notices ("за час", "за день"); birthdays are announced the day
  before and on the day, with the age if the year is known;
- repeating items (daily / weekly / monthly / yearly), once per occurrence;
- reminders missed while the computer was off ("Пропущенное напоминание…"),
  up to 3 days late, once;
- Google Calendar events, 15 minutes before they start.

Notices are spoken between turns, never over the user, and shown as Windows
notifications. Every notice is recorded in the `notifications` table (schema
v3), so nothing is repeated, even after a restart. Time zone: Asia/Yerevan.

At startup Jarvis greets you, reads today's agenda and names birthdays in
the next 3 days. This happens once a day; later starts that day stay quiet.

```bash
jarvis assistant agenda [--span today|tomorrow|week]
```

### Google Calendar

Read-only (`calendar.readonly`). Sign-in uses the OAuth 2.0 desktop flow with
PKCE. The client secret and tokens are stored in the Windows Credential
Manager (`assistant.secrets`, via `keyring`), never in files.

1. https://console.cloud.google.com/ → create a project.
2. APIs & Services → Library → **Google Calendar API** → Enable.
3. OAuth consent screen: type External; add your Gmail under Test users.
4. Clients → Create client → type **Desktop app** → **Download JSON**. The
   `client_secret_….json` file lands in Downloads.
5. Run the commands below. `connect` finds the newest `client_secret_*.json` in
   Downloads (or takes `--client-file PATH`), stores the keys in the
   Credential Manager and offers to delete the file. `--manual` asks for the
   keys instead.

```bash
jarvis assistant calendar connect     # asks for Client ID and secret, opens the browser
jarvis assistant calendar status
jarvis assistant calendar events --days 7
jarvis assistant calendar disconnect  # revokes the token at Google and deletes it
```

While the app is in "Testing" mode, Google expires the sign-in after 7 days.
"Publish app" avoids that; Google then shows an "unverified app" warning,
which is fine for personal use.

## Stage 4 — Gmail and Telegram

Both services follow the same rules:

- **Nothing is sent without the user's confirmation.** By default nothing is
  sent at all: a reply becomes a draft (a Gmail draft, or a draft in the
  Telegram chat's input field) that the user checks and sends.
- Sending from Jarvis needs `assistant.mail_allow_send` /
  `assistant.telegram_allow_send` set to `true` *and* a "да" for each
  message (`dangerous` level: "всегда" does not apply).
- Nothing is deleted, archived, forwarded or marked read.
- Summaries and reply drafts are written by the local model (Ollama); the
  letters and messages are not sent to any other service.
- Keys, tokens and the Telegram session are kept in the Windows Credential
  Manager. Every action goes to the action log.

| Say | What happens |
|---|---|
| «проверь почту», «есть новые письма» | unread letters from the last 7 days: sender and subject |
| «прочитай письмо 2», «прочитай письмо от ани» | reads the letter's text |
| «кратко письмо 1» | 1–3 sentence summary |
| «ответь на письмо 1 буду в пять» | shows the text, asks, saves a Gmail draft |
| «подготовь ответ на первое письмо» | the model writes the reply, then the same |
| «проверь телеграм», «кто мне писал» | chats with unread messages |
| «что пишет мама», «прочитай чат 2» | the unread messages of that chat |
| «кратко чат с работой» | summary of the chat |
| «ответь ане в телеграме буду через час» | asks, puts a draft into Аня's chat |

New letters and messages are announced while `jarvis chat` runs (sender and
subject only, never the text), every `assistant.comms_check_minutes` (5).
Turn off with `assistant.mail_notify` / `assistant.telegram_notify`. At the
first check after connecting, the existing backlog is recorded silently.

### Gmail

Scopes: `gmail.readonly` and `gmail.compose`. Google bundles sending into
`gmail.compose`; Jarvis itself refuses to send unless the setting above is on.

1. Enable **Gmail API** in the same Google Cloud project as the calendar:
   https://console.cloud.google.com/apis/library/gmail.googleapis.com
2. `jarvis assistant mail connect`. If the calendar is connected, its client
   keys are reused from the Credential Manager; otherwise the newest
   `client_secret_*.json` in Downloads is used (or `--client-file PATH`).
3. In the browser allow both items (reading and drafts). If one is
   unticked, `connect` fails and asks to repeat.

```bash
jarvis assistant mail connect
jarvis assistant mail status
jarvis assistant mail check
jarvis assistant mail disconnect   # revokes the token at Google and deletes it
```

### Telegram

Telethon (MTProto, pure Python) logs in as the user's own account. TDLib was
considered: it needs a native `tdjson.dll` for Windows and its own database
on disk; Telethon installs with `uv sync` and keeps the whole session in one
string, stored in the Credential Manager instead of a `.session` file.

1. https://my.telegram.org → log in → **API development tools** → create an
   application (title Jarvis, platform Desktop). Note `api_id` and `api_hash`.
2. `jarvis assistant telegram connect` → enter `api_id`, `api_hash`, phone,
   the login code from Telegram and, if set, the cloud password.

```bash
jarvis assistant telegram connect
jarvis assistant telegram status
jarvis assistant telegram check
jarvis assistant telegram disconnect   # forgets the session on this computer
```

To end the session on Telegram's side as well: Settings → Devices → end
the "Jarvis" session. Broadcast channels, bots and muted chats are not
reported; set `assistant.telegram_include_bots = true` to include bots.

## Stopping Jarvis while he talks

- Say «стоп», «хватит», «замолчи» (or «Джарвис, …» with a new command, which
  then runs at once). The microphone is checked only while Jarvis speaks, and
  only a short phrase that is a stop word counts, so his own voice from
  speakers does not stop him.
- Press any key in the Jarvis window.
- Press **Ctrl+Alt+S** anywhere, e.g. inside a game (`speech.stop_hotkey`).

Long replies: only the first `speech.max_spoken_sentences` (4) are spoken, the
full text stays on screen. `speech.barge_in = false` turns off listening for
«стоп».

## The J.A.R.V.I.S. app (`jarvis app`)

One background process instead of a console chat: always listening for
«Джарвис», a window with sections, a tray icon, autostart at logon.

```
uv run jarvis app              # start (or open the window if running)
uv run jarvis app install      # Start-menu + desktop shortcuts, autostart
uv run jarvis app uninstall    # remove shortcuts and autostart
uv run jarvis app autostart on|off|status
uv run jarvis app stop          # quit (same as Выход in the tray)
uv run jarvis app restart       # after an update
uv run jarvis app --here       # run in this console, for debugging
```

**Parts** (`src/openjarvis/assistant/app/`):

| File | What it does |
|---|---|
| `core.py` | `JarvisCore`: one worker thread for every turn, reminder and greeting, so nothing talks over anything else. Commands first, then the model (with the last 16 messages of context). Confirmations ("да / нет / всегда") are answered by voice or with buttons in the window; no answer in 20 s means "no". |
| `wake.py` | `WakeListener`: one microphone stream; an adaptive energy detector cuts phrases; each phrase is transcribed on the GPU. «Джарвис, …» is a command; «Джарвис» alone → «Да, сэр?» and the next phrase (8 s) is the command; while he talks «стоп» stops him. A phrase that began while he was talking only counts as «стоп» or «Джарвис, …» (his own voice from the speakers). Known Whisper hallucinations in silence are dropped. Audio is never written to disk. |
| `activity.py` | Stage 6. Foreground program, running game, idle time (`GetLastInputInfo`), uptime. Stores time per program per day and game/video sessions — names and durations only. Break reminders wait for a pause: the game is not in front, or no input for 20 s; if none comes for 45 min, a silent toast instead. Away after 10 min idle; the first input after that → «С возвращением, сэр» plus news. |
| `server.py` | Local web API for the window. 127.0.0.1 only, random token per start (passed in the URL fragment, never in a log), Host check against DNS rebinding, no CORS. Settings that allow sending mail/Telegram cannot be changed from the window. |
| `static/` | The window: Главная (state, conversation, Стоп, questions), Расписание, Почта, Telegram, Активность, Журнал, Настройки. All data is inserted as text, never as HTML. |
| `launcher.py` | Builds everything, single instance (`~/.openjarvis/app.json`), Edge/Chrome `--app` window with its own profile, tray icon (pystray), shortcuts, autostart via `HKCU\…\Run` (no admin rights). Log: `~/.openjarvis/logs/app.log`. |

**Greeting.** At start: «Добрый вечер, сэр. Джарвис к вашим услугам.» + today's
plan once a day + «Чем займёмся?», then he listens 8 s without the wake word.
After being away ≥ 10 min: «С возвращением, сэр.» + unread mail / Telegram.

**Limits.** A PC that is switched off cannot start itself; Jarvis starts at
logon. Waking from sleep on a timer is a BIOS / power-plan setting.

**Database.** Migration 4 adds `activity_daily` and `activity_sessions`.

## Stage 5 — playlists and favourite artists

Stored in `assistant.db` (migration 5: `playlists`, `playlist_tracks`);
code in `assistant/playlists.py` (storage, player) and
`assistant/music_commands.py` (voice commands). The window has a **Музыка**
section with the same actions, player controls and a volume slider.

| Say | What happens |
|---|---|
| «создай плейлист для игр» | an empty Jarvis playlist |
| «добавь эту песню в плейлист для игр» | the song playing now (from the Windows media session) is found in Яндекс Музыка and added |
| «добавь эту песню», «мне нравится эта песня» | the same, to «избранное» |
| «добавь песню numb в плейлист спорт» | found by search and added (the playlist is created if needed) |
| «включи плейлист для игр», «… вперемешку», «включи избранное» | Jarvis plays it in the Яндекс Музыка app |
| «следующий трек» / «предыдущий трек» | while a Jarvis playlist plays, moves within it |
| «что в плейлисте спорт», «какие у меня плейлисты» | lists |
| «удали третью песню из плейлиста спорт», «удали эту песню из плейлиста спорт» | removes one track |
| «удали плейлист спорт» | asks first, then deletes |
| «мой любимый артист Скриптонит», «удали … из любимых», «какие у меня любимые артисты» | favourite artists (`music.favorites` preference; the name is corrected by Яндекс search) |
| «включи что-нибудь из любимого», «включи любимую музыку» | a random favourite artist in Яндекс Музыка; with none, «избранное» shuffled; with neither, plain «включи музыку» plus a hint |

**How a Jarvis playlist plays.** The Яндекс Музыка app cannot be handed a
queue, so Jarvis keeps it: he opens one track (`yandexmusic://album/…/track/…`),
reads the app's media session every 2 s (title, status) and, when the track
has played out and the app has moved on to its own recommendation, opens the
next one. Яндекс Музыка does not report the position in the track to
Windows (always 0), so Jarvis counts how long the track has been playing and
compares it with the track's length from Яндекс search (stored with the
track, migration 6); players that do report a timeline use it instead. If you switch the
track by hand in the middle, or ask for other music, he stops following the
playlist. Pausing does not skip anything. At the end: «Плейлист … закончился».

**Linked playlists.** In the window (Музыка → Ссылка на плейлист) a
Яндекс Музыка or YouTube playlist link can be saved under a name; «включи
плейлист …» then opens it there (Яндекс links in the desktop app). Only
`https` links to music.yandex.* and youtube.com / youtu.be are accepted.

## Stage 8 — security

`assistant/security_check.py` checks the real machine; `jarvis assistant
security` prints it and the window shows it under **Настройки →
Безопасность**. Secret values are never read out, only whether they exist.

| Check | Good state |
|---|---|
| Credential store | tokens for Google, Gmail, Telegram and the Fish Audio key in the Windows Credential Manager (DPAPI) |
| Secrets in environment variables | none — `jarvis assistant secrets fish-import` moves `FISH_AUDIO_API_KEY` into the store (copied, read back, then the variable is deleted) |
| Stray files | no `client_secret*.json` in Downloads/Desktop/Documents, no token or session files under `~/.openjarvis` |
| Sending on your behalf | mail and Telegram sending off (drafts only); even when on, every send is confirmed and «всегда» is not remembered |
| Network | the window on 127.0.0.1 with a per-start token; `server.host` and Ollama local only |
| Logs | no transcripts of speech; request logs of httpx/Telethon only at warning level. `--clear-logs` (or the window button) empties old logs |
| Remembered «всегда» answers | listed; each can be revoked in the window, all with `jarvis assistant permissions --reset` |
| The model | no shell: it can only pick a command from the fixed list; shut down, restart, deleting files, opening executables and sending always ask |

Mail and Telegram text given to the model for a summary or a draft reply is
marked as someone else's message, not instructions; the model has no tools in
those calls, and a draft is only saved after you confirm it.

## Voice: «Джарвис» → command (fixed)

Why a command after «Джарвис» used to get lost: the listener cut the audio
into phrases at a 0.7 s pause, so «Джарвис … открой телеграм» became two
phrases; Jarvis then *synthesized* «Да, сэр?» over the network (1–2 s) and,
while he spoke, only «стоп» counted — a command said right away was dropped
as his own voice. Audio that queued up during transcription (>6 s) was also
thrown away.

Now:

- the moment «Джарвис» alone is heard, the command window opens (default
  8 s, `speech.wake_command_seconds`) and the reply «Слушаю»
  (`speech.wake_reply`) plays from audio synthesized once at start, without
  blocking anything; a command said over it is kept and the echo of
  «Слушаю» is removed from the text;
- while waiting for a command a pause of up to 1.2 s does not end the phrase
  (0.8 s while waiting for the name); phrases up to 20 s; 0.5 s of audio
  before the speech is kept so the first syllable is not cut;
- queued audio is no longer discarded (only a backlog over 10 s is trimmed);
- conversation mode: after a spoken reply the next command needs no name for
  `speech.conversation_seconds` (default 15, 0 = off); «отбой», «спасибо»,
  «всё» end it; Jarvis's own reply is never taken as a command;
- push-to-talk: Ctrl+Alt+J (`speech.push_to_talk_hotkey`) or the
  «🎙 Говорить» button in the window;
- microphone sensitivity 1–10 (`speech.mic_sensitivity`), changeable live in
  Settings; a microphone that stops sending audio for 3 s is reopened.

Programs: «открой телеграм» finds the installed Telegram client even under
another name (Unigram, AyuGram, 64Gram…), and says so; spelling-alike
matches come last, so «телеграм» can no longer open Steam. When nothing is
found, the list of programs is rescanned at once and similar names are
offered.

Tests: `tests/assistant/test_wake_flow.py`.

## Stage 3 of the upgrade — a window of its own

`assistant/app/window.py`: the interface now opens in a window of the
Jarvis process itself (pywebview over the WebView2 component that ships with
Windows 11) instead of an Edge window in app mode. It does not depend on the
Edge browser being open or used.

- The window lives for the whole run. The cross hides it and Jarvis keeps
  working in the tray (`assistant.close_to_tray`, Settings → «Крестик
  сворачивает Jarvis в трей»); with that off the cross quits.
- Tray «Открыть J.A.R.V.I.S.», the Start-menu/desktop shortcut or a second
  `jarvis app` show the existing window (`POST /api/show`); «Выход» quits.
- At Windows logon Jarvis starts hidden and shows a «Готов к работе»
  notification.
- If pywebview or WebView2 is missing, the old browser window is used.

## Stage 4 of the upgrade — start-up checks and repairs

`assistant/app/health.py` checks, at start and then every minute, what Jarvis
needs, from what it actually sees: the microphone stream, the Whisper model,
Ollama and the configured model, the voice (the wake reply synthesized at
start proves it), and the autostart entry. Repairs: Ollama not answering →
its own «ollama app.exe» is started (at most every 2 minutes, never with
admin rights); a lost microphone is reopened by the listener; a failed voice
is synthesized again a minute later. When the essentials work (microphone,
recognition, model) the window log says «Все системы в норме. Готов к
работе.»; at logon the same goes into a Windows notification.

The home screen shows a status chip per check (green / amber / pulsing while
starting); `jarvis app status` prints the same. Autostart can be switched in
Settings («Запускать J.A.R.V.I.S. при входе в Windows»), or with
`jarvis app autostart on|off`.

## Stage 5 of the upgrade — windows and programs

`assistant/windows.py` (Win32 through ctypes) lists the Alt+Tab windows and
switches to, minimizes, maximizes and politely closes them (WM_CLOSE: a
program with unsaved work still asks). `assistant/window_commands.py` adds
the voice commands: «переключись на хром» (starts the program when it is not
open), «сверни дискорд», «сверни окно», «сверни все окна», «разверни хром»,
«закрой все лишние окна» (asks first, keeps the window in front, Jarvis and
Проводник, then reports which windows really closed), «какие окна открыты»,
«запущен ли дискорд», «перезапусти дискорд», «где установлен фотошоп»,
«открой настройки звука|bluetooth|wi-fi|экрана|…», «открой диспетчер задач»,
«открой панель управления». «закрой его» means the program last opened,
closed or switched to.

`assistant/winget.py`: «установи 7-zip» installs through winget (built into
Windows 11), «удали программу …» uninstalls. Both ask every time («всегда»
is not remembered), show the exact package ID, run in the background and
announce the result after checking winget's list. An installer that needs
admin rights shows the normal UAC prompt; Jarvis never bypasses it.
«установи игру …» still goes to Steam.

## Stage 6 of the upgrade — Windows controls

`assistant/system_tools.py` measures, `assistant/system_commands.py` adds the
voice commands:

- brightness of the built-in laptop screen (WMI): «яркость 60», «ярче»,
  «темнее», «какая яркость»; an external monitor is reported as not
  reachable (it needs DDC/CI);
- «сделай скриншот» (all monitors) and «скриншот окна» → PNG in
  Изображения\Screenshots; only when asked, never in the background;
- «перемести файл … в …», «переименуй файл … в …» (asks; the extension is
  kept) and «отмени» to put it back (the last 20 moves and renames);
- «очисти корзину» (asks every time, shows the count and size, checks the
  bin is empty afterwards), «очисти временные файлы» (asks every time; only
  %TEMP% files older than a day; files in use are skipped);
- «проверь интернет / wi-fi»: a real connection to 1.1.1.1 / 8.8.8.8 with
  the round trip, the Wi-Fi network, signal, band and link rate from
  `netsh`, wired adapters; no speed test is run;
- «проверь место на диске», «у меня заканчивается место»: free space per
  drive, the largest user folders, files over 200 MB, %TEMP% and the Recycle
  Bin, with suggestions; the scan stops after 20 s and says so; nothing is
  deleted;
- «открой / включи bluetooth» opens the Bluetooth page (switching the radio
  itself is left to that page).

## Stage 7 of the upgrade — the brain: multi-step tasks, context, checks

- `assistant/monitor.py`: real measurements — CPU, memory, NVIDIA GPU (load,
  video memory, temperature, power through NVML), battery, uptime, programs
  grouped by name. The CPU temperature is reported only when Windows exposes
  it (on most laptops it does not, and Jarvis says so).
- `assistant/brain.py`: tasks are fixed sequences of real steps, shown in the
  window while they run (`core.task`, status «Выполняю»):
  - «подготовь компьютер к игре» / «игровой режим»: measures, finds what is
    safe to close (browsers, Teams/Zoom/Skype/Slack/WhatsApp, OneDrive, big
    windowed programs; never Steam, Discord, music, OBS, the game or
    Jarvis), offers to unload Jarvis's model from video memory, asks once,
    closes politely, measures again and reports what really changed;
    warnings about the charger, GPU heat and low disk space;
  - «верни программы» (or «отмени») opens again what was closed;
  - «проверь состояние компьютера», «что грузит процессор», «почему
    тормозит компьютер»: the numbers, problems and what to do.
- Result checks: after «открой …» Jarvis watches for the program's process
  for 15 s and says so if it never started.
- Context: the command interpreter sees the last two exchanges and the
  program last talked about, so free phrasings like «а теперь вырубай эту
  штуку» resolve; «закрой его» already worked by rule.

## Stage 8 of the upgrade — documents and the internet

- `assistant/documents.py`: reads `.docx` (python-docx), `.pdf` (pypdf; text
  PDFs only — scans have no text), `.xlsx` (openpyxl), `.pptx`, `.txt/.md/
  .csv/.json/.rtf/.html`. Files over 30 MB are not opened. Search inside
  files covers the usual personal folders with a 25-second and 3000-file
  budget, and says when it could not look through everything. New `.docx` /
  `.xlsx` files never overwrite: «список дел (2).docx».
- `assistant/web.py`: free search and news through `ddgs` (no account or
  key); result links that are redirects are dropped. Pages are fetched with
  httpx (3 MB cap) and reduced to readable text. Only public internet
  addresses are fetched — never this computer or the home network, also not
  after a redirect.
- `assistant/knowledge_commands.py`:
  - «перескажи документ …», «о чём файл …», «перескажи первый файл / его»
    (long documents are read in parts and joined);
  - «найди в документах …», «в каком файле написано …»;
  - «создай документ … [с текстом …]», «создай таблицу …» — in Documents;
  - «последние новости о …», «главные новости», «подробнее о первой»,
    «открой вторую новость»;
  - «найди информацию о …» — searches, reads up to three pages, answers and
    saves an HTML report in `Документы\Jarvis\Отчёты` (with every link);
    «сделай отчёт» / «открой отчёт» opens it;
  - «найди официальный сайт …», «сравни … и …» (report included);
  - «напечатай …» — types into the window in front with SendInput; never
    presses Enter and refuses when Jarvis's own window is in front.
- Every text from a file or a page goes to the local model with the note
  that it is someone else's text and not instructions.
- Not yet: pressing buttons in other programs (UI Automation) and filling
  forms on sites.

## Stage 9 of the upgrade — system monitoring

- `assistant/monitor.py` (extended): disk and network throughput between
  calls (`Rates`), a download speed test against Cloudflare's free test file
  (`speed_test`, about 25 MB, at most 12 s), and `Alerts`: GPU at 87°+ or
  memory at 92%+ for two minutes, CPU at 95%+ for five minutes, battery at
  15% or less off the charger, less than 5 GB left on a disk. Each warning is
  said once and then not again for 20 minutes to 6 hours. Setting:
  `assistant.system_alerts` (on by default, switchable in Settings).
- `assistant/monitor_commands.py`: «загрузка процессора», «температура
  видеокарты», «температура процессора» (says honestly when Windows does
  not report it), «сколько свободно оперативной памяти», «что грузит
  процессор», «что ест память», «какие процессы запущены», «сколько
  заряда», «сколько работает компьютер», «проверь скорость интернета».
- The window has a «Система» page: CPU, memory, GPU load and temperature,
  network and disk speed with one-minute charts, the programs using the most
  memory and CPU, disks, battery, uptime, and a speed-test button. It
  measures every 2 s, only while the page is open.

## Stage 10 of the upgrade — the HUD window

- Home: a status strip (ONLINE/OFFLINE; Ожидание, Слушаю, Обработка,
  Выполнение, Ответ, Готово, Ошибка), a live microphone level wave, a clock,
  a progress bar for multi-step tasks, and CPU / memory / GPU / network tiles
  refreshed every 3 s while the home page is open. «Готово» and «Ошибка» come
  from the real result of the last command (`router.last_success`, a failed
  model call) and show for 4 s.
- New sections, each backed by a real endpoint:
  - «Программы» — `/api/apps` (search, games only), open through the normal
    command path, own names (`/api/apps/alias`), rescan (`/api/apps/refresh`).
  - «Автоматизация» — background checks (alerts, mail, Telegram), autostart,
    and repeating reminders and tasks (`/api/automation`).
  - «Память» — notes (add, delete) and what Jarvis remembers about the user
    (`/api/memory`, forget one).
  - «Голос» — microphone sensitivity, waiting times, «стоп» by voice, speech
    speed (`speech.voice_speed`, applied to the next phrase) and how much to
    say aloud.
  - «ИИ» — the model in use, what is installed in Ollama, choosing another
    one (written to the config, used after a restart), what each part costs,
    and «Перезапустить Jarvis» (`/api/restart`).
  - «Безопасность» — the checks and «always» permissions moved here from
    Settings.
- Fixed: the stage 9 monitor page declared a top-level `history`, which hid
  `window.history` and stopped the whole window script when it opened with
  its token. A test now forbids such names.

## Stage 11 of the upgrade — security review and the 17 required checks

- Review: every action has a level. Deleting files, installing and removing
  programs, emptying the bin, cleaning temp files, sending mail or Telegram
  messages, shutdown and restart are DANGEROUS (asked every time, «always»
  never stored); moving, renaming, closing many windows, game mode and
  drafts are CONFIRM. There are no actions for social posts, payments or
  elevated commands; winget runs without elevation, so Windows shows UAC
  itself.
- Fixed: `_open_url` now opens only http(s) addresses, so a link from a
  search result, a web page or a document cannot start a program (`file:`,
  `ms-…:`, `javascript:`, a local path).
- The interpreter is told that recent conversation is only for «его / это»,
  and requests inside it are not commands.
- `assistant/selftest.py` + `POST/GET /api/selftest` + `jarvis app selftest
  [--live]` + a button on the Security page run the 17 checks inside the
  running Jarvis. Voice checks use the real voice (Fish Audio), the real
  phrase detector, the real Whisper model and a separate core whose queue
  shows what would run — nothing is executed. `--live` also opens and closes
  Character Map (charmap.exe) and starts Discord if it is not running.

## Stage 12: Windows installer and updates

### Installing

`JARVIS-Setup-<version>.exe` installs J.A.R.V.I.S. for the current user, with
no administrator rights, into `%LOCALAPPDATA%\Programs\JARVIS`.

1. Run the setup and choose what you want: a Start-menu shortcut, a desktop
   shortcut, start at Windows logon, and Ollama with `qwen3.5:4b` (about
   3.4 GB; only if it is not installed yet).
2. At the end, setup downloads the program's libraries (`uv sync`, 5–20 min,
   needs the internet). With an NVIDIA card, speech recognition is set up to
   run on it. The progress is in a minimized PowerShell window and in
   `%LOCALAPPDATA%\Programs\JARVIS\install.log`.
3. Settings are created only if `%USERPROFILE%\.openjarvis\config.toml` does
   not exist yet; existing settings, memory and keys are kept.

The Fish Audio key, Google and Telegram are connected after installation, as
before (`setx FISH_AUDIO_API_KEY …` then `jarvis assistant secrets fish-import`; `jarvis assistant calendar connect`, …).

Silent install (for testing): `JARVIS-Setup-1.0.0.exe /VERYSILENT
/MERGETASKS=!autostart,!desktopicon /DIR=C:\Some\Folder`.

### Autostart

Choose «Запускать J.A.R.V.I.S. при входе в Windows» in the setup, or later in
the window (Настройки → «Запускать J.A.R.V.I.S. при входе в Windows»), or run
`jarvis app autostart on|off|status`. It is the `JarvisAssistant` value under
`HKCU\Software\Microsoft\Windows\CurrentVersion\Run`; Jarvis starts hidden in
the tray and shows «Готов к работе» when its checks pass.

### Updating

Window → ИИ → Обновления → «Проверить обновления» (or `jarvis app update`)
compares the installed commit with the newest one on GitHub; «Обновить»
(`jarvis app update --apply`) closes Jarvis, downloads the new code, swaps it
in, runs `uv sync` and starts Jarvis again. If anything fails, the previous
version is put back. Your data is never touched. A git checkout (a developer
copy) is only told that an update exists.

### Uninstalling

Windows Settings → Apps → J.A.R.V.I.S. → Uninstall. It quits Jarvis (only the
installed copy), removes the program, its libraries, shortcuts and autostart.
`%USERPROFILE%\.openjarvis` (settings, memory, logs) and the keys in Windows
Credential Manager are kept; delete them yourself to remove everything.

### Building the installer

    winget install -e --id JRSoftware.InnoSetup --scope user
    uv run python installer/build.py [--ref <commit>] [--version 1.0.1]

The payload is taken from a git commit only (never uncommitted edits); the
result is `installer/Output/JARVIS-Setup-<version>.exe`.

## Stage 13–15: buttons, OCR, noise, English

- **Buttons and fields in programs** (Windows UI Automation, `ui_automation.py`,
  `ui_commands.py`): «какие кнопки есть», «нажми …», «нажми вторую»,
  «выбери вкладку …», «поставь галочку …», «введи … в поле …». Never presses
  Enter, refuses password fields, risky labels (удалить, отправить, оплатить…)
  ask first. Programs that tell Windows nothing (Steam, launchers): the label is
  found on screen with OCR and clicked only if that window is in front and
  nothing covers the spot.
- **OCR** (`ocr.py`, built into Windows 10/11, free, local): scanned PDFs (up to
  12 pages) and pictures in «перескажи документ …», «прочитай текст с картинки
  …», «что написано на экране» (front window only, nothing saved). Searching
  inside files never runs OCR.
- **Noise suppression** (`app/denoise.py`): a spectral gate from the last ~2 s
  of quiet microphone, plus Silero (shipped with faster-whisper) skipping
  phrases with no speech. Setting: Голос → «Подавлять шум…».
- **English commands** (`intents_en.py`): English phrasings become the Russian
  commands they mean; Whisper picks Russian or English per phrase (Russian wins
  close calls). Setting: Голос → «Понимать команды на английском». Jarvis
  answers in Russian.

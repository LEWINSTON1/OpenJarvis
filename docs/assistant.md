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

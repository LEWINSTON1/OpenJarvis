# OIL EMPIRE

Idle tycoon for Android (portrait): grow an old garage into a global petroleum empire — garage → gas stations → oil wells → refinery → logistics → international network.

Engine: **Godot 4.7.2-stable**, GDScript, GL Compatibility renderer. Languages: English, Russian.

| Garage | Missions | Offline report | Settings (RU) |
|---|---|---|---|
| ![](docs/screenshots/03_goal_claimable_en.png) | ![](docs/screenshots/10_missions_ru.png) | ![](docs/screenshots/07_offline_en.png) | ![](docs/screenshots/11_settings_ru.png) |

## Current status — Phase 2 (v0.2.0)

Working and covered by automated tests:
* Main menu (Play/Continue, New game with confirmation, Settings, language switch).
* Isometric garage: customers drive in, queue, refuel, pay and leave; missed customers drive past.
* Fuel purchasing (50 L batch / fill tank) limited by cash and tank space; sales at retail price; profit tracked with weighted average cost.
* Upgrades: Fuel dispenser (pump speed) and Storage tank (capacity, requires dispenser Lv 1).
* HUD: cash, fuel with fill bar, income per minute, business stats.
* Save/load: versioned + checksummed, atomic write, backup, corruption recovery, autosave every 30 s and on pause/exit.
* English/Russian, switchable at runtime.
* Phase 2: roadside sign (customer traffic), dispenser up to Lv 20, fuel attendant (auto-restock, wages), offline earnings up to 8 h with a summary screen and clock-tamper protection, 10 tutorial missions (Missions tab, claim once), music/ambience/effects with volume sliders, vibration toggle, consent-gated analytics layer (nothing is sent).

Not yet implemented (see `TODO.md`): later stages, monetization, Android export. Known limitations are listed in `TODO.md`.

## Running

```bash
# Desktop run (editor binary from https://godotengine.org or GitHub releases, 4.7.2-stable)
godot --path oil_empire                 # play
godot --path oil_empire --editor        # open the editor
```

## Browser build

```bash
GODOT=godot tools/build_web.sh build/web   # Web export (no threads), binaries packed into index.data.js
```

The output runs from any static host (no special headers needed) and on a phone's browser.

## Tests

```bash
cd oil_empire
GODOT=/path/to/godot tests/run_tests.sh            # all tests, exit code 0 = pass
GODOT=/path/to/godot tests/run_tests.sh --filter=save   # subset
```

Screenshots of the real UI (needs a display, e.g. Xvfb):

```bash
xvfb-run -a godot --path . --rendering-driver opengl3 --resolution 720x1280 \
  res://tools/screenshot.tscn -- --out=/tmp/oil_empire_shots
```

## Documents
* `DEVELOPMENT_PLAN.md` — environment report, versions, phases, risks
* `ARCHITECTURE.md` — layers, systems, save format, testing
* `ECONOMY_BALANCE.md` — formulas, parameters, throughput tables
* `TODO.md` — roadmap and known limitations
* `CHANGELOG.md`

## Repository notes
The game lives in `oil_empire/` and is self-contained (its own `.gitignore`). Never commit keystores, passwords or `export_credentials.cfg`.

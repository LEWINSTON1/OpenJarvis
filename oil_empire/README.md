# PETROLEUM EMPIRE

Idle tycoon for Android (portrait): grow an old garage into a global petroleum empire — garage → gas stations → oil wells → refinery → logistics → international network.

Engine: **Godot 4.7.2-stable**, GDScript, GL Compatibility renderer. Languages: English, Russian.

| Home | Upgrades | Profile | New stage | Finance |
|---|---|---|---|---|
| ![](store/graphics/en/1_home.png) | ![](store/graphics/en/2_upgrades.png) | ![](store/graphics/en/6_profile.png) | ![](store/graphics/en/3_refinery.png) | ![](store/graphics/en/8_finance.png) |

## Current status: v2.1.1

Release candidate; not on Google Play. State, open work and next step: `PROJECT_STATUS.md`. Checked items with results: `docs/RELEASE_CHECKLIST.md`. How to publish: `store/PUBLISHING.md`. New in 2.1 (the main map: a motorway, 16 plots of land and 14 enterprises to place on them) and 2.0: `CHANGELOG.md`.

New in 1.0 (rules in `scripts/empire/`, numbers in `data/empire/`): the story with Mark, player levels with locks and rewards, a skill tree, staff, the cafe and six more objects by the garage, a world map with ten cities, day and night and weather with real effects, events with decisions, rival companies that grow by themselves, buying companies (cash, loan, shares, talks), reputation and brand, weekly tasks and long-term goals. Details: `CHANGELOG.md`, `docs/PLAN_1.0.md`.

| Story | Your land | World map | Skills | Buying a company |
|---|---|---|---|---|
| ![](docs/screenshots/30_intro_ru.png) | ![](docs/screenshots/m30_home_ru.png) | ![](docs/screenshots/50_map_ru.png) | ![](docs/screenshots/42_company_skills_ru.png) | ![](docs/screenshots/46_deal_ru.png) |

### Earlier versions

Working and covered by automated tests:
* Main menu (Play/Continue, New game with confirmation, Settings, language switch).
* Isometric garage: customers drive in, queue, refuel, pay and leave; missed customers drive past.
* Fuel purchasing (50 L batch / fill tank) limited by cash and tank space; sales at retail price; profit tracked with weighted average cost.
* Upgrades: Fuel dispenser (pump speed) and Storage tank (capacity, requires dispenser Lv 1).
* HUD: cash, fuel with fill bar, income per minute, business stats.
* Save/load: versioned + checksummed, atomic write, backup, corruption recovery, autosave every 30 s and on pause/exit.
* English/Russian, switchable at runtime.
* Phase 2: roadside sign (customer traffic), dispenser up to Lv 20, fuel attendant (auto-restock, wages), offline earnings up to 8 h with a summary screen and clock-tamper protection, 10 tutorial missions (Missions tab, claim once), music/ambience/effects with volume sliders, vibration toggle, consent-gated analytics layer (nothing is sent).

* Phase 3: business stages (stage 2 "Fuel Business" with requirements and a cost), Stations tab with three gas stations (several pumps, automatic supply, operating costs, 4 upgrades each), daily missions, 11 achievements, offline earnings for stations.

* Phase 4: stages 3 "Oil Extraction" and 4 "Refinery", Industry tab: three oil fields with wells and pumpjacks, crude storage in barrels, a refinery turning crude into gasoline and diesel, bulk market sales with auto-sell, offline earnings for the industry.

* Phase 5: stage 5 "Logistics" (fuel trucks, depot, delivery queue, own supply of your stations, delivery contracts in 3 regions), research tree (12 projects), stage 6 and prestige with permanent Legacy (called Reputation before 1.0), Company tab.

Not yet implemented: real ads and purchases with their consent flow (only the foundation exists, `docs/MONETIZATION.md`). Known limitations are listed in `TODO.md`.

### Look

A living 3D cartoon world (low-poly, toon lighting) that every screen looks into: cars and fuel trucks drive between the locations along one road, pumpjacks rock, the refinery smokes, people, cows, sheep, ducks and birds go about their day. All models are original and built in code from primitive meshes; the only external asset is the Nunito font (SIL Open Font License, see `assets/fonts/Nunito-OFL.txt`).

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

## Android build

```bash
export ANDROID_HOME=/path/to/android-sdk          # platform 36, build-tools 36, NDK 29.0.14206865; JDK 17+
tools/build_android.sh apk build/test.apk         # test build, debug key
tools/build_android.sh aab build/release.aab      # Google Play bundle, unsigned unless your key is in the environment
```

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

Screenshots of the 1.0 screens, and a bot that plays the game to measure its pace:

```bash
xvfb-run -a godot --path . --rendering-driver opengl3 --resolution 720x1280 res://tools/screenshot_empire.tscn -- --out=/tmp/shots
godot --headless --path . res://tools/balance_bot.tscn -- --hours=4
```

## Documents
* `DEVELOPMENT_PLAN.md` — environment report, versions, phases, risks
* `ARCHITECTURE.md` — layers, systems, save format, testing
* `ECONOMY_BALANCE.md` — formulas, parameters, throughput tables
* `TODO.md` — roadmap and known limitations
* `CHANGELOG.md`

## Repository notes
The game lives in `oil_empire/` and is self-contained (its own `.gitignore`). Never commit keystores, passwords or `export_credentials.cfg`.

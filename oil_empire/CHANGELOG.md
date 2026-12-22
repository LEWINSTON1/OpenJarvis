# Changelog — OIL EMPIRE

All notable changes are documented here. Format: [Keep a Changelog](https://keepachangelog.com/), versions: SemVer.

## [0.4.0] — 2026-12-22 — Phase 4: Oil extraction and refinery (stages 3–4)

### Added
- **Stage 3 "Oil Extraction"** (2 stations + $60K sales, $10,000) and **stage 4 "Refinery"** (3,000 bbl produced + 4 wells, $30,000).
- **Industry tab** (appears with stage 3), driven by `data/industry/industry.json` and the pure `Industry` module:
  - Oil fields: Prairie ($15K, 4 wells), Desert ($90K, 6 wells, 2.5× output), Offshore ($400K, 8 wells, 6×); each needs the previous one.
  - Wells with pumpjack levels (+25 % per level, 10 levels) and running costs; crude storage in barrels (400 bbl, +400 per level). A full storage stops the wells.
  - Refinery ($45K): 15 bbl/min, 45 % gasoline + 30 % diesel per barrel (159 L), product tanks, running costs. Upgrades: capacity, efficiency (yield up to 95 %, ratio kept), product tanks. Capacity above the crude supply is shown in red.
  - Bulk market prices for crude ($50/bbl), gasoline ($0.75/L) and diesel ($0.80/L); auto-sell switch and a Sell button per product. Auto-sell keeps 2 minutes of crude for the refinery.
  - Statuses: working, storage full, no crude, no cash (a part that cannot pay its running cost stops; cash never goes negative).
- Offline earnings include the oil industry (same step function in one-minute steps, matches live play within 0.1 %); the offline report shows oil revenue separately.
- Home statistics show crude in storage and crude produced from stage 3.
- 6 achievements, daily mission targets for stages 3–4, analytics events `first_oil_well` and `first_refinery`.
- Save format v4 with a v3 → v4 migration.
- 29 new tests (180 total).

### Changed
- The offline report's "Station costs" row is now "Running costs" (it includes wells and the refinery).

## [0.3.0] — 2026-12-22 — Phase 3: Stage 2 Fuel Business

### Added
- **Business stages** (`data/progression/stages.json`, `Progression`): stage 2 "Fuel Business" opens at $4,000 sales revenue + dispenser Lv 6, for $1,000. Home shows a card with the requirements and their progress. Tabs appear with their stage (Stations from stage 2).
- **Gas stations** (`data/stations/stations.json`, `Stations`): Roadside ($2,500), Highway ($15,000) and City ($50,000), each needing the previous one. 2–4 pumps (up to 6), automatic fuel purchases at wholesale, operating costs per minute. A station that cannot pay its costs closes for the moment ("No cash"); cash never goes negative.
- Station upgrades: extra pump, fast pumps, advertising (traffic), storage. Each shows its effect on the station's profit per minute, in red when it would not help.
- **Daily missions**: 3 per day from 5 templates, targets and rewards by stage, reset at local midnight, claim once per day, protected against clock changes.
- **Achievements**: 11 long-term goals (revenue, customers, liters, stage, stations, upgrades, daily missions), announced when reached, reward claimed once.
- Missions tab: Daily / Getting started / Achievements sections; finished tutorial moves to the bottom.
- Offline earnings include stations (shared cash, closed form per business unit).
- Save format v3 with a v2 → v3 migration.
- 38 new tests (151 total).

### Changed
- `OfflineProgress` uses one two-phase calculation for the garage and every station.
- Lifetime profit in stats is net of wages and station costs.

## [0.2.0] — 2026-12-22 — Phase 2: Stage 1 completion & offline

### Added
- **Fuel attendant** (first employee, $250): restocks the tank below 30 %, paid $3/min; stops working when unpaid, never causes debt.
- **Roadside sign** upgrade: +20 % customer arrivals per level (5 levels), unlocks at dispenser Lv 6.
- **Offline earnings**: closed-form calculation, 8 h cap, summary screen ("Welcome back!"), clock-tamper protection, saved right after crediting. Gaps over 5 s while running (frozen browser tab, background) are credited silently.
- **Tutorial missions**: 10 missions with cash rewards, Missions tab with a badge, current goal on the home screen. Rewards can be claimed once.
- **Audio**: `AudioManager` with Music and SFX buses; original synthesized click, cash, pour, upgrade, reward and error sounds, music loop and road ambience (`tools/gen_audio.py`).
- Settings: music and effects volume, vibration, analytics consent.
- `AnalyticsManager`: consent-gated (off by default), allow-listed events, identifier-only parameters, pluggable backend; no data leaves the device in this version.
- Save format v2 with a v1 → v2 migration (old saves load and are credited for time away since they were saved).
- 45 new tests (113 total), including an offline-vs-live comparison and UI tests for missions, hiring, offline dialog and settings.

### Changed
- Dispenser level cap raised from 6 to 20 (useful together with the sign).
- Business stats show wages paid; lifetime profit is net of wages.

### Fixed
- Found by tests during development: offline formula paid wages that could not have been afforded; missing `COMMON_OK` translation.

## [0.1.1] — 2026-12-22 — Browser build

### Added
- Web export preset (no threads) and `tools/build_web.sh`, which packs the engine binaries into a script file so the game runs on hosts that only serve text files.
- Test that every EN/RU character exists in the built-in font (the browser has no system font fallback).

### Fixed
- "→" in upgrade effects showed as a box in the browser; replaced with "›".
- Upgrade requirement showed "Lv. 1.0" instead of "Lv. 1".

## [0.1.0] — 2026-12-21 — Phase 1: Foundation & Garage

### Added
- Godot 4.7 project (portrait, GL Compatibility), folder structure per spec.
- Autoloads: `GameManager`, `SaveManager`, `LocalizationManager`, `Settings`.
- Pure domain modules: `GameConfig`, `GameState`, `Economy`, `Upgrades`, `GarageSim`, `SaveCodec`, `NumberFormat`.
- Data files: `data/economy/garage.json`, `data/upgrades/garage_upgrades.json`, `data/localization/strings.csv` (EN/RU).
- Main menu, garage home screen with procedural isometric scene and car animations, settings screen.
- Fuel purchasing, automatic customer service and sales, dispenser and tank upgrades.
- Save system: versioned envelope, SHA-256 checksum, temp-verify-rename writes, rolling backup, corrupt-file quarantine, newer-version write protection, migration chain, autosave/pause/exit saves, archive before new game.
- Reusable UI components: resource counter, upgrade card, confirmation dialog, toast; theme with type variations.
- Original SVG icons and app icon.
- Test runner + 67 automated tests (unit, integration, UI flow); screenshot tool.
- Docs: development plan, architecture, economy balance, TODO.

### Balance
- Starting fuel raised from 60 L to 120 L after testing showed the tank ran dry in < 1 minute.
- Dispenser upgrade capped at level 6 in Phase 1 (beyond it, arrivals — not pumping — limit sales).

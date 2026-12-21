# OIL EMPIRE — TODO

## Phase 1 — Foundation & Garage ✅ (2026-12-21)
- [x] Environment inspection, dependency recommendations, plan/architecture/balance docs
- [x] Project skeleton, folder structure, 4 autoloads, theme
- [x] Data-driven config with validation
- [x] Garage simulation (customers, queue, dispenser, tank), fuel purchasing, sales
- [x] Upgrades: dispenser speed, storage tank (with prerequisite)
- [x] Main menu, garage home screen (isometric), settings screen
- [x] EN/RU localization with runtime switching
- [x] Versioned, checksummed, atomic save with backup, corruption quarantine, migrations, autosave
- [x] Automated tests (67) + screenshot tool

## Phase 2 — Stage 1 completion & offline (next)
- [ ] First employee: auto-buys fuel below a threshold (configurable budget)
- [ ] Customer traffic upgrade (raises arrival rate); lift dispenser level cap
- [ ] OfflineManager: closed-form offline earnings, 8 h cap, clock-tamper guards, summary screen
- [ ] Audio: buses, button/upgrade/cash SFX, ambient loop, music; volume + mute settings
- [ ] Tutorial missions (MissionManager v1) with claimable, non-repeatable rewards
- [ ] Analytics abstraction (no-op backend) with first events (tutorial, first upgrade)
- [ ] Haptics on purchase (Android vibrate, optional setting)

## Phase 3 — Stage 2 Fuel Business
- [ ] ProgressionManager, stage unlock conditions, navigation tabs appear progressively
- [ ] Multiple dispensers/tanks, employees, additional stations (Stations tab)
- [ ] Daily missions, first achievements

## Phase 4 — Oil extraction & refinery (Industry tab)
## Phase 5 — Logistics, research tree, prestige (Company tab)
## Phase 6 — AdMob rewarded ads, Play Billing, consent (UMP), analytics backend (Shop tab)
## Phase 7 — Android release: SDK, export preset, adaptive icon, signing, AAB, store listing EN/RU, privacy policy, Data safety

## Known limitations (Phase 1)
- Android build not produced: Android SDK cannot be downloaded in the current environment (`dl.google.com` blocked). No `export_presets.cfg` yet (will be created and verified together with the SDK).
- No audio yet; settings therefore show no volume controls.
- No offline progression yet: time while the app is closed is not credited (planned Phase 2). Long frame hitches (> 0.5 s) are not fully simulated.
- Simulation keeps running while the menu/settings are open (intended idle behaviour) but is paused when the app is closed.
- Only the Home and Settings tabs exist; other tabs from the spec appear with their stages.
- Number formatting uses "$1,234 / 12.3K" for both languages (not locale-specific grouping).
- Cars visually overlap briefly when many events happen at once (e.g. after a long frame); gameplay is unaffected.
- Tested on desktop Linux (headless + Xvfb software rendering) only; not yet on a physical Android device.

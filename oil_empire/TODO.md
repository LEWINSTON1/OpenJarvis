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

## Phase 2 — Stage 1 completion & offline ✅ (2026-12-22)
- [x] Fuel attendant: auto-restocks below 30 % of the tank, wage as operating expense
- [x] Roadside sign (customer traffic); dispenser cap raised to 20 (no dead levels)
- [x] Offline earnings: closed form, 8 h cap, clock-tamper guards, summary screen, silent credit for short gaps
- [x] Audio: Music/SFX buses, original generated SFX/music/ambience, volume sliders (0 = mute)
- [x] 10 tutorial missions, Missions tab with badge, claim-once rewards stored in the save
- [x] Analytics layer: consent (off by default), allow-listed events, no free text, no provider yet
- [x] Vibration on taps (Android, optional setting)
- [x] Save format v2 with v1 → v2 migration; 113 automated tests

## Phase 3 — Stage 2 Fuel Business ✅ (2026-12-22)
- [x] ProgressionManager (`Progression`): data-driven stages, unlock conditions + cost, tabs appear progressively
- [x] Gas stations with several pumps, tanks, automatic fuel purchases, operating costs (Stations tab)
- [x] Station upgrades (pumps, speed, advertising, storage)
- [x] Daily missions, achievements
- [x] Offline earnings for stations; save v3 + migration; 151 tests

## Phase 4 — Oil extraction & refinery ✅ (2026-12-22)
- [x] Stages 3–4 with unlock conditions; Industry tab
- [x] Oil fields, wells, pumpjacks, crude storage (bbl, 159 L)
- [x] Refinery: crude → gasoline + diesel, configurable yields, capacity, product storage, input starvation
- [x] Bulk market sales with auto-sell; offline credit; save v4; 180 tests
- [ ] Pumpjack and refinery animations (isometric scenes) — moved to the visual pass

## Phase 5 — Logistics, research tree, prestige (Company tab)
## Phase 6 — AdMob rewarded ads, Play Billing, consent (UMP), analytics backend (Shop tab)
## Phase 7 — Android release: SDK, export preset, adaptive icon, signing, AAB, store listing EN/RU, privacy policy, Data safety

## Known limitations (as of Phase 4)
- Android build not produced: Android SDK cannot be downloaded in the current environment (`dl.google.com` blocked). No `export_presets.cfg` yet (will be created and verified together with the SDK).
- Offline earnings use the average customer (closed form), so they can differ from live play by a few percent. With an attendant, fuel left in the tank after an absence is approximate.
- Rewarded "double offline earnings" is not offered yet: it needs the AdMob plugin (Phase 6). `OfflineProgress.apply` already accepts a multiplier.
- Audio is not verified by ear: tests check buses, volumes and persistence; the browser plays sound only after the first tap.
- Vibration was not tested on a device.
- Simulation keeps running while the menu/settings are open (intended idle behaviour) but is paused when the app is closed.
- Tabs so far: Home, Stations (stage 2), Industry (stage 3), Missions, Settings. Research, Company and Shop appear with their stages.
- Oil and refined fuel are sold to a bulk market. Stations still buy their fuel at the wholesale price; supplying them from your own refinery needs trucks (Phase 5, logistics).
- The Industry tab is made of cards: there are no pumpjack or refinery animations yet (planned with the isometric visual pass).
- Stations are not drawn as isometric scenes yet: they run on the steady-state model and are shown as cards. The garage keeps its car-by-car simulation and has a single dispenser (multiple pumps exist at stations).
- After an absence a station's tank holds about what it held before (offline buys what is sold); live play keeps it topped up. Totals agree within 2 %.
- Daily missions: moving the device clock forward brings the next day's set early (offline credit for the jump stays capped at 8 h).
- Number formatting uses "$1,234 / 12.3K" for both languages (not locale-specific grouping).
- Cars visually overlap briefly when many events happen at once (e.g. after a long frame); gameplay is unaffected.
- Tested on desktop Linux (headless + Xvfb software rendering) only; not yet on a physical Android device.

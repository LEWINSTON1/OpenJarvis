# Project status: Petroleum Empire 2.1.0 (2026-12-24)

Release candidate. Built, **not published**. Branch `claude/modest-ritchie-jecg2l`; 1.1.0 is commit `e2bbed6`, 1.0.0 is `6161450`.

## Done in 2.1.0
New main map: motorway, land, building on plots (`CHANGELOG.md`).

| Area | Files |
|---|---|
| Rules, data | `scripts/empire/land.gd`, `sites.gd`, `cafe.gd`; `data/empire/land.json`, `sites.json`, `levels.json`; save format 7 (`scripts/systems/save_codec.gd`) |
| World | `scripts/ui/world/highway.gd`, `service_lot.gd`, `service_kit.gd`, `world_hub.gd`, `world_window.gd`, `garage_lot.gd`, `kit.gd` |
| Screens | `scripts/ui/empire/plot_box.gd`, `service_box.gd`, `scripts/ui/screens/game_screen.gd` |
| Tests | `tests/unit/test_land.gd`, end of `tests/integration/test_world.gd`; pictures: `tools/screenshot_empire.gd --part=map1..map3` |

Decisions: fixed plots instead of a free grid (easy on a phone, nothing can overlap); moving is free, so a hasty choice never blocks a large building; stations, oil fields, refinery and depot stay where they were along the road. The owner's reference picture did not arrive; the map follows the text. Restore point: local tag `v2.0.0-backup` (commit `1688eba`).

## Done in 2.0.0
Corporation, strategies, investments, events with options, station managers, technology tree, offers, streak, season, chain profit, living service area, sounds (`CHANGELOG.md`).

| Area | Files |
|---|---|
| Rules | `scripts/empire/corporation.gd`, `offers.gd`, `station_managers.gd`, `investments.gd`, `events.gd`, `advisor.gd`, `business.gd`, `scripts/progression/season.gd` |
| Data | `data/empire/` (corporation, offers, events, cities), `data/progression`, `data/research` |
| Screens | `scripts/ui/empire/invest_sheet.gd`, `strategy_sheet.gd`, `growth_sheet.gd`, `tech_tree.gd`, `event_dialog.gd`, `enterprises_page.gd`, `world_map.gd`, `chain_card.gd` |
| World, sound | `scripts/ui/world/service_lot.gd`, `stations_area.gd`, `industry_area.gd`, `world_hub.gd`; `tools/gen_audio.py` (`sfx_20`) |
| Tests | `tests/unit/test_empire_v2.gd`, `test_v2_world.gd` |

Decisions: strategies can be changed every 10 minutes; seasons give tasks only, no bonus to income; the manager's purchases are capped at 25 % of the cash. Save format 6. Restore point: local tag `v1.3.0-backup` (commit before part 1).

## Done in 1.3.0
Causes and fixes of three reported faults: silence, no keyboard, achievements that looked ready (`CHANGELOG.md`). Files: `default_bus_layout.tres`, `scripts/systems/audio_manager.gd`, `settings.gd`, `scripts/ui/components/name_field.gd`, `mission_card.gd`, `scripts/progression/missions.gd`, `data/missions/achievements.json`, `tools/gen_music.py`, `tools/web/pe_page.js`, `tools/build_web.sh`, `tests/unit/test_achievements.gd`, `test_audio.gd`.

Traps: never add audio buses at run time (web); most emulators report a hardware keyboard, and then the engine does not open the screen keyboard.

## Done in 1.2.0
Full redesign of the interface (design system in `ARCHITECTURE.md`), 39 illustrations, 76 icons, new map, visible upgrade levels, construction animation, monetization foundation. Rules, prices and saves unchanged. Files: `scripts/ui/**`, `assets/art`, `assets/icons/3d`, `scripts/monetization/`, `data/monetization/`, `tests/unit/test_monetization.gd`.

Decision: the version number goes up to 1.2.0 because Android installs an update only over a lower number; this is the candidate for the public "1.0" release.

## Done in 1.1.0
Profile with 15 avatars, full-screen Home, one title bar, stage journeys, lesson, level progression, finance report, history, daily gift, boosts, unlock announcements, new upgrade cards, master volume and sounds, economy pacing, Android icon/splash/presets/build script, store materials. Details: `CHANGELOG.md`.

## Main files
| Area | Files |
|---|---|
| Rules | `scripts/empire/profile.gd`, `boosts.gd`, `ledger.gd`, `data/empire/boosts.json`, `data/progression/stages.json` |
| Home, navigation | `scripts/ui/screens/game_screen.gd`, `scripts/ui/main.gd`, `scripts/ui/components/screen_bar.gd`, `goal_chip.gd`, `fly_layer.gd` |
| New windows | `scripts/ui/profile/*`, `scripts/ui/empire/stage_cutscene.gd`, `unlock_banner.gd`, `guide_overlay.gd`, `privacy_sheet.gd` |
| Art, sound | `tools/art/*`, `assets/avatars`, `assets/portraits`, `assets/launcher`, `tools/gen_audio.py`, `tools/gen_music.py` |
| Android, store | `export_presets.cfg`, `tools/build_android.sh`, `store/` |
| Tests | `tests/unit/test_profile.gd`, `tests/integration/test_studio_ui.gd` |

Architecture: `ARCHITECTURE.md`. Balance: `ECONOMY_BALANCE.md`.

## Open
1. Owner: real-phone test (speed, sound, touch), upload key, Play Console (`store/PUBLISHING.md`).
2. Real ads and purchases: need the owner's AdMob and Play Console accounts; foundation ready, not shown in the game.
3. Late game (foreign countries, big rivals) is covered by tests, not by a full playthrough; the bot has played 8.5 h of 1.1 and 7 h each of 2.0 and 2.1.
4. City enterprises have no 3D scenes of their own.
5. iPhone: nothing Android-only in the game code; no iOS preset or build (needs a Mac and an Apple account).

Known limitations: `TODO.md`.

## Next step
Play on two or three real phones, fix what shows up, then upload the signed bundle to Internal testing.

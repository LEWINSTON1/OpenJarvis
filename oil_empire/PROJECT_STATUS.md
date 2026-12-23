# Project status: Petroleum Empire 1.2.0 (2026-12-23)

Release candidate. Built, **not published**. Branch `claude/modest-ritchie-jecg2l`; 1.1.0 is commit `e2bbed6`, 1.0.0 is `6161450`.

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
| Art, sound | `tools/art/*`, `assets/avatars`, `assets/portraits`, `assets/launcher`, `tools/gen_audio.py` |
| Android, store | `export_presets.cfg`, `tools/build_android.sh`, `store/` |
| Tests | `tests/unit/test_profile.gd`, `tests/integration/test_studio_ui.gd` |

Architecture: `ARCHITECTURE.md`. Balance: `ECONOMY_BALANCE.md`.

## Open
1. Owner: real-phone test (speed, sound, touch), upload key, Play Console (`store/PUBLISHING.md`).
2. Real ads and purchases: need the owner's AdMob and Play Console accounts; foundation ready, not shown in the game.
3. Late game (foreign countries, big rivals) is covered by tests, not by a full playthrough; the bot has played 8.5 h.
4. City enterprises have no 3D scenes of their own.
5. iPhone: nothing Android-only in the game code; no iOS preset or build (needs a Mac and an Apple account).

Known limitations: `TODO.md`.

## Next step
Play on two or three real phones, fix what shows up, then upload the signed bundle to Internal testing.

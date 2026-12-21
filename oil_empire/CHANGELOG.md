# Changelog — OIL EMPIRE

All notable changes are documented here. Format: [Keep a Changelog](https://keepachangelog.com/), versions: SemVer.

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

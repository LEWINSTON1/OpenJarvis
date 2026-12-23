# Monetization foundation

Nothing here is visible to the player in this version: no ad button, no shop, no
seasonal event. The base providers are "no ads" and "no store", so nothing is offered.

| Part | File |
|---|---|
| Interface to an ad SDK | `scripts/monetization/ad_provider.gd` |
| Rules: cooldown, daily limit, one reward per confirmed video | `scripts/monetization/rewarded_ads.gd` |
| Interface to a store SDK | `scripts/monetization/store_provider.gd` |
| Saved limits and paid orders (each purchase token pays once) | `scripts/monetization/shop_state.gd` |
| Seasonal events by date | `scripts/monetization/live_events.gd` |
| Data | `data/monetization/*.json` |

Offers wired into the game: doubling offline revenue (offline window), a free sales
boost (gifts window), ten minutes off the current research (company, lab).

## Connecting AdMob later
1. The owner creates the app and rewarded ad units in AdMob and a consent message.
2. Add a Godot 4 AdMob plugin for the used engine version; use Google's test units until release.
3. Write a class that extends `AdProvider`; emit `rewarded(ticket)` only from the SDK's
   "user earned reward" callback, `closed` when the window goes away.
4. In `scripts/ui/main.gd` call `GameManager.ads.set_provider(...)`.
5. Update the privacy policy, the Data safety form ("contains ads", advertising ID) and permissions.

## Connecting Google Play Billing later
1. The owner creates the products in the Play Console; list them in `products.json`.
2. Extend `StoreProvider`; verify the purchase, then emit `purchase_verified`.
3. Call `GameManager.set_store(...)`. A shop screen has to be made: there is none now.

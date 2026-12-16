# IONIQ 5 companion app — design

## Intent
A personal iOS app for one 2022+ IONIQ 5 (Hyundai USA) that does what Bluelink / BetterBlue do,
but with a much sleeker, Tesla-like, dark UI. BetterBlue already works; the only complaint is how it looks.

## Goals
- Four tabs, icon tab bar with small labels: **Car, Climate, Charge, Map**.
- Car tab follows the reference screenshot: header (nickname · IONIQ 5 · settings), big lock state,
  "Last status" line, odometer flanked by a fan (climate on?) and bolt (charging?) indicator,
  car image, battery % + range card near the bottom, then a 2×2 grid: **Lock, Unlock, Start summer, Start winter**.
- Climate: big thin temperature with ▲▼, one power ring, round toggles: front defrost, rear defrost,
  driver seat heat, passenger seat heat — each seat cycles **Off → 1 → 2 → 3**. No steering-wheel heat (not on this car).
- Charge: % with limit marker, AC (home) and DC (fast) limits, start/stop, off-peak window,
  "This week": mi/kWh, kWh used, estimated cost (user enters $/kWh once), energy breakdown bar.
- Map: parked location, address, Directions (Apple Maps), recent trips list (no routes — Hyundai doesn't provide them).

## Anti-goals
- **Never risk the 12V battery.** The app only ever reads Hyundai's server-cached status
  (`fetchVehicleStatus(cached: true)`). No timers or background polling that wake the car.
  A live "Refresh from car" exists only behind the info button on the status line, with a 15-minute cooldown.
  Commands (lock, climate, …) only go out on an explicit tap.
- No re-implementing the Hyundai API.

## Approaches considered
1. **New SwiftUI app + BetterBlueKit as a Swift package** — chosen. Clean UI from scratch, API fixes come from upstream.
2. Fork BetterBlue and reskin — keeps widgets/Watch, but you fight their UI structure and merges get messy.
3. Write our own API client — rejected; pointless duplication of a maintained MIT library.

## Decided how
- SwiftUI, iOS 17+, BetterBlueKit pinned to a known commit (tags aren't semver).
- Project defined with XcodeGen (`project.yml`) so it's plain text and easy to regenerate.
- Credentials (email, password, PIN) in the Keychain. Region USA, brand Hyundai.
- Demo mode with sample data, so the UI runs in the simulator without touching the car.

## Builder's calls (Claude's, correct if wrong)
- Pull-to-refresh re-reads the *cached* status only.
- After a command, the app re-reads cached status after ~20 s rather than waking the car to verify.
- Presets default to Summer 68 °F / Winter 72 °F, 10 min, editable in Settings.
- Car image: an `IONIQ5` image asset if you add one; otherwise a styled SF Symbol placeholder.

## Later (not now)
Widgets, Watch app, Live Activities, Siri/Shortcuts, "cool features".

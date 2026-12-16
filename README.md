# IONIQ 5 companion app

A clean, dark iPhone app for a Hyundai IONIQ 5 (US Bluelink accounts). It replaces the
stock app for everyday use, and it's built to never drain the 12V battery.

Unofficial. Not affiliated with or endorsed by Hyundai.

<p>
  <img src="docs/screenshots/car.png" width="200" alt="Car tab">
  <img src="docs/screenshots/trips.png" width="200" alt="Recent trips with drive scores">
  <img src="docs/screenshots/drive-score.png" width="200" alt="Trip detail with drive score">
  <img src="docs/screenshots/live-activity.png" width="200" alt="Charging Live Activity">
</p>

## Features

- **Car:** lock and unlock, one-tap Cool down and Warm up presets (press and hold to edit), 12V level, and door, trunk and hood status. When something is open, it glows on the car.
- **Climate:** temperature, run time, front and rear defrost, and seat heat levels.
- **Charge:** charging rate, time left and finish time, AC and DC limits, off-peak window, weekly energy, an 8-week efficiency chart, and a monthly recap you can share.
- **Map:** where the car is parked, directions in Apple Maps, Google Maps or Waze, and recent trips with a drive score.
- **Widgets:** Home Screen and Lock Screen widgets, plus a charging Live Activity on the Lock Screen and Dynamic Island.
- **Siri and Shortcuts:** "Warm up IONIQ 5", "Lock IONIQ 5", "IONIQ 5 battery", and more.
- **Reminders:** a left-open reminder for an unlocked car or an open door, trunk or hood, and a low-12V warning.

## Protecting the 12V battery

Asking the car for a fresh status wakes its modem, and doing that too often can drain the
12V battery. So the app almost always reads the status Hyundai last saved instead. It only
asks the car itself when:

- you pull to refresh or tap "Refresh from car" (at most once every 15 minutes);
- you send a command;
- the left-open reminder confirms an unlocked car or an open door, trunk or hood before
  alerting you (at most once per parking stop).

If the 12V level reads below 60%, it stops waking the car on its own.

Your login is stored only in the iOS Keychain. If Hyundai rejects your PIN, the app stops
sending commands until you enter it again, so it can't use up your remaining attempts and
lock your PIN.

## Build

Requires Xcode 26+ and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
xcodegen
open Ioniq.xcodeproj
```

Before you build, edit `project.yml`:

- Set `DEVELOPMENT_TEAM` to your own team ID.
- Set the bundle IDs and the app group to a prefix you own.

The app group also appears in the two `.entitlements` files and in `Shared/CarSnapshot.swift`.
A free Apple developer account works. Apps installed with a free account stop opening after
7 days until you reinstall them.

To try it without a car, tap **Try demo mode** on the sign-in screen.

## Credits

The Hyundai API client is [BetterBlueKit](https://github.com/schmidtwmark/BetterBlueKit) by
Mark Schmidt (MIT license). The car render is © Hyundai Motor America. IONIQ and Bluelink are
trademarks of Hyundai.

## License

MIT

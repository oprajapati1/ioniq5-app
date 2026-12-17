<div align="center">

# IONIQ 5

[![Tests](https://github.com/oprajapati1/ioniq5-app/actions/workflows/tests.yml/badge.svg)](https://github.com/oprajapati1/ioniq5-app/actions/workflows/tests.yml)

**A sleek, dark, Tesla-style iPhone app for the Hyundai IONIQ 5. It protects your 12V battery.**

Lock it, warm it up, watch it charge, and see what's open, from an app that feels like it
belongs on an iPhone. Works with US Bluelink accounts.

<img src="docs/screenshots/hero.png" alt="Climate, Car and Charge tabs" width="900">

<sub>Unofficial. Not affiliated with or endorsed by Hyundai.</sub>

</div>

---

## Why

The stock app is slow, cluttered and asks the car for a fresh status every time you open it,
waking the car's modem and wearing down the 12V battery. This app reads the status Hyundai has
already saved, and asks the car itself only when you tell it to or when a reminder needs to
confirm something.

## The tour

### 🚗 Car

<table>
<tr>
<td width="300"><img src="docs/screenshots/car.png" width="280"></td>
<td>

Everything you check before you walk out the door.

- **Lock state** with the time of the last status.
- **The car shows what's wrong.** An open door, the trunk, the hood or a low tire gets a
  glowing marker right on the car.
- **12V level** and an **all-good / alerts** chip under the car. Tap either for details.
- **Battery %** and **range**.
- **Lock / Unlock** and one-tap **Cool down / Warm up**. Press and hold a preset to change its
  temperature, run time, defrost and seat heat.
- Pull down to refresh.

</td>
</tr>
<tr>
<td width="300"><img src="docs/screenshots/health.png" width="280"></td>
<td>

**Car health.** Tap the status line or a chip:

- **12V battery** level, rated Healthy, OK or Low, with a 30-day trend from every status the
  app has read.
- **Doors, trunk & hood**, each reported separately.
- **Tire pressure**, per tire.
- **Refresh from car** asks the car itself for a fresh status, at most once every 15 minutes.

</td>
</tr>
</table>

### 🌡️ Climate

<table>
<tr>
<td width="300"><img src="docs/screenshots/climate.png" width="280"></td>
<td>

- A big temperature dial and a run time from 5 to 30 minutes.
- **Cool down** and **Warm up** presets: tap to start, hold to edit.
- **Front and rear defrost**.
- **Driver and passenger seat heat**: tap to cycle Off → Low → Medium → High.

</td>
</tr>
</table>

### ⚡ Charge

<table>
<tr>
<td width="300"><img src="docs/screenshots/charge.png" width="280"></td>
<td width="300"><img src="docs/screenshots/trends.png" width="280"></td>
</tr>
<tr>
<td colspan="2">

- **Live charging:** rate in kW, time left and finish time, with your limit marked on the bar.
- **Charge limits** for home (AC) and fast charging (DC), and your **off-peak window**.
- **This week:** mi/kWh, kWh used, estimated cost, and where the energy went (driving, climate,
  accessories, battery care).
- An **8-week efficiency chart** and **this month** at a glance.
- **Records:** most efficient trip, longest trip, average trip.

</td>
</tr>
</table>

### ✨ Monthly recap

<table>
<tr>
<td width="300"><img src="docs/screenshots/recap.png" width="280"></td>
<td>

A Spotify Wrapped-style look back at each month:

- miles, trips and hours behind the wheel;
- energy used, cost to charge, and **savings vs. a gas car** (plus CO₂ avoided);
- efficiency vs. last month;
- **"Regen gave you 45 free miles"**;
- your best drive, longest drive, and the day you drive most;
- **Share recap**, which makes a square card for Messages or Instagram.

</td>
</tr>
</table>

### 🗺️ Map & trips

<table>
<tr>
<td width="300"><img src="docs/screenshots/map.png" width="280"></td>
<td width="300"><img src="docs/screenshots/trip.png" width="280"></td>
</tr>
<tr>
<td colspan="2">

- **Where you parked**, with the street address, and directions in **Apple Maps, Google Maps
  or Waze**.
- **Public chargers**: flip the switch under the map from **Car** to **Chargers**. You get every
  fast charger in view, on every network, from the US Department of Energy's station list, with
  **live availability** from Google. Pins show the top speed for *your* plugs: teal has a free stall,
  orange is all in use, dark means no live feed. Below the map, a list ranks them **Best** first
  (free stalls, speed, distance, reliability), or by Closest or Fastest. Each row shows the network,
  "5 of 20 free · 6 min ago", plugs, price and a **Go** button. The list follows the map as you
  move it, and tapping a pin jumps to its row. The arrow in the map's corner brings you back to the car.
- **Recent trips**, each with a **drive score** ring from 0 to 100.
- Tap a trip for the breakdown. The score weighs **efficiency** (compared with *your* usual
  trip), **regen** and **top speed**, plus one tip on what would have helped most. You also see
  where every watt went.

</td>
</tr>
</table>

### 📱 Lock Screen, Dynamic Island & widgets

<table>
<tr>
<td width="300"><img src="docs/screenshots/lock.png" width="280"></td>
<td>

- **Charging Live Activity** on the Lock Screen: %, car, limit, rate, time left and finish time.
- **Dynamic Island:** ⚡ % with a live countdown, and an expanded view when you press and hold.

  <img src="docs/screenshots/island.png" width="300">

- **Home Screen widgets with buttons:** Lock and your climate presets right on the widget
  (Stop while climate runs). Unlock only opens the app. After a tap, the widget follows the
  command: *Sending… → Waiting for car… → Locked · confirmed*.

  <img src="docs/screenshots/widgets.png" width="540">

- **Lock Screen widgets:** a battery ring, a % and range rectangle, and a one-line version
  above the clock.

Widgets never hold your login: their buttons run inside the app, in the background.

</td>
</tr>
</table>

### ✅ Every command, followed through

Hyundai accepting a command isn't the same as the car doing it. After you lock, start climate
or stop charging (from the app, a widget, Siri or a notification), a banner tracks it:
**Sending to car… → Waiting for car… → Locked · confirmed**. It only says *confirmed* once the
car's own report shows it, and says so plainly when the car hasn't reported. Waiting only
re-reads Hyundai's saved status, so it never wakes the car.

### 🗣️ Siri & Shortcuts

> "Hey Siri, **warm up IONIQ 5**" · "**cool down IONIQ 5**" · "**lock IONIQ 5**" ·
> "**IONIQ 5 battery**" · "**stop IONIQ 5 climate**"

They also show up in the Shortcuts app, so you can automate them. For example, warm up at
7:30 on weekdays when it's cold. Unlock asks you to confirm, and only works when your iPhone
is unlocked.

### 🔔 Reminders

- **Left-open reminder:** if the car still looks unlocked, or a door, the trunk or the hood is
  open, after 5, 10, 15 or 30 minutes, the app asks the car once to confirm. It alerts you only
  if the car agrees, with a **Lock** button right in the notification.
- **Low 12V warning** when the 12V level drops below 60%.

## 🔋 How it protects your 12V battery

Every time an app asks the car for a fresh status, the car's modem wakes up. Done too often,
that drains the 12V battery, which is how cars end up dead in the driveway. So this app:

| | Wakes the car? |
|---|---|
| Opening the app, switching tabs, widgets, Live Activity, background refresh | **Never.** It reads Hyundai's saved status. |
| Pull to refresh / **Refresh from car** | Yes, at most **once every 15 min**, even across app restarts. Attempts that time out count too, since they may still wake the car. Pull to refresh skips it when the 12V is low |
| Commands (lock, climate, charge) | Yes, only when you send one |
| Left-open reminder | **At most once per parking stop**, never when the 12V is low, and not if the car already reported since |
| Following a command | **Never.** It waits for the car's own report |

**Also:**

- Your login lives only in the **iOS Keychain**.
- If Hyundai rejects your PIN, the app stops sending commands until you re-enter it, so it
  can't burn through your attempts and lock your PIN.

---

## 🛠️ Install it on your iPhone

There's no App Store version. You build it yourself, for free, in about 10 minutes.

**You need:**

- a **Mac** with **[Xcode](https://apps.apple.com/app/xcode/id497799835)** (free, from the Mac
  App Store);
- a free **Apple ID** (a paid developer account isn't required);
- an iPhone on **iOS 18 or later**, and a USB cable;
- a **US MyHyundai / Bluelink account** with your 4-digit PIN.

### 1. Get the code

```bash
git clone https://github.com/oprajapati1/ioniq5-app.git
cd ioniq5-app
```

### 2. Sign in to Xcode once

Open Xcode, then go to **Settings → Accounts → +** and sign in with your Apple ID. A free
account shows up as "*Your Name* (Personal Team)".

### 3. Run the setup script

```bash
./setup.sh
```

It installs [XcodeGen](https://github.com/yonaskolb/XcodeGen) with Homebrew if you don't have
it, then asks for two things:

- **Team ID:** it tries to find yours automatically. If it can't, leave it empty and pick your
  team in Xcode later.
- **Bundle prefix:** something only you use, like `com.yourname`.

It saves both in `Local.xcconfig`, which git ignores, then generates and opens the Xcode
project.

### 4. Build to your phone

1. Plug in your iPhone and tap **Trust** on the phone.
2. On the phone, turn on **Settings → Privacy & Security → Developer Mode** and restart when
   asked.
3. In Xcode, pick your iPhone at the top of the window and press **▶︎** (⌘R).
4. The first time, iOS blocks the app. On the phone, go to **Settings → General → VPN & Device
   Management**, tap your Apple ID and choose **Trust**.
5. Open **IONIQ 5** and sign in with your MyHyundai email, password and PIN. Or tap
   **Try demo mode** to look around without a car.

> **Free Apple ID limit:** the app stops opening after **7 days**. Reinstalling restarts the
> clock, and your login and settings stay. A paid Apple Developer account extends this to a year.

### 6. Renew automatically (optional)

```bash
./renew.sh --schedule
```

Every 4 hours your Mac checks, and when the app is within 2 days of expiring it rebuilds and
reinstalls it, then sends you a notification. No cable needed: once, with the phone plugged in,
open Xcode → **Window → Devices and Simulators** and tick **Connect via network**. After that
it works over Wi-Fi as long as the Mac is awake and logged in and the phone is on the same network.

- `./renew.sh`: renew right now.
- `./renew.sh --status`: when it expires, and the last runs.
- `./renew.sh --unschedule`: turn it off.

### 7. Charger data (optional)

Chargers on the Map tab work out of the box with the DOE's shared `DEMO_KEY`, which allows only a
few searches an hour. For your own keys, add these to `Local.xcconfig` and run `xcodegen`:

```
NLR_API_KEY = your-free-key            # https://developer.nlr.gov/signup/ (free, instant)
GOOGLE_PLACES_KEY = your-places-key    # optional: live "3 of 4 free" counts
```

For the Google key: in Google Cloud, enable **Places API (New)**, create an API key, restrict
it to **iOS apps** with your bundle ID (`<prefix>.ioniq`) and to Places API (New) only. Then, under
**Quotas**, set `SearchTextRequest per day` to **32**. Google's free tier is 1,000 searches a
month, so that cap keeps it free. The app also caps itself at 30 a day and reuses an area's
counts for 3 minutes.

### 5. Make it yours

- **Widgets:** long-press the Home Screen or Lock Screen, tap **Edit → Add Widget**, and search
  for "IONIQ 5".
- **Siri:** just say "Warm up IONIQ 5". Phrases also appear in the Shortcuts app.
- **Settings** (top-right slider icon): nickname, lock-row style, the left-open reminder,
  climate presets, electricity price and your Bluelink PIN.

### Troubleshooting

| Problem | Fix |
|---|---|
| "No account for team" / signing errors | Check you're signed in under Xcode → Settings → Accounts, then pick your team in the target's **Signing & Capabilities**, or set it in `Local.xcconfig` and run `xcodegen`. |
| "Failed to register bundle identifier" | Someone already uses that prefix. Put a more unique one in `Local.xcconfig`, then run `xcodegen`. |
| "Maximum App IDs reached" | Free accounts can create a limited number of App IDs per week. Wait a few days, or reuse an earlier prefix. |
| "Invalid PIN" | Check the PIN in the MyHyundai app first. After a rejection, this app pauses commands until you re-enter it under **Settings → Bluelink PIN**. |
| Refresh says "No reply from car" | Normal after the car has been parked for hours: it ignores wake-ups to protect its 12V. You're seeing the last saved status. |

---

## Tests

About 50 tests cover the rules that matter most:

- the 12V and wake-up limits;
- the PIN lockout guard;
- the left-open reminder;
- command tracking against a pretend car;
- the widget buttons;
- drive scores and the monthly recap.

A test also renders the widgets to images. They run on every push (badge above), or locally:

```bash
xcodebuild test -project Ioniq.xcodeproj -scheme Ioniq -destination 'platform=iOS Simulator,name=iPhone 17'
```

## How it's built

- **SwiftUI** on iOS 18, with `@Observable` state.
- **WidgetKit** and **ActivityKit** for widgets and the Live Activity, sharing data through an
  App Group.
- **App Intents** for Siri and Shortcuts.
- **Swift Charts** for the efficiency and 12V charts.
- **[DOE station API](https://developer.nlr.gov/docs/transportation/alt-fuel-stations-v1/)**
  and **Google Places API (New)** for chargers and live availability.
- **BGTaskScheduler** for background refresh.
- **[BetterBlueKit](https://github.com/schmidtwmark/BetterBlueKit)** talks to Hyundai's
  Bluelink API.
- **[XcodeGen](https://github.com/yonaskolb/XcodeGen)** generates the project from
  `project.yml`. Your team and prefix live in `Local.xcconfig`.

```
Ioniq/          the app: Views/ (one file per screen), Services/ (Hyundai, sync, reminders, Siri)
IoniqWidgets/   Home and Lock Screen widgets, charging Live Activity
Shared/         theme, car render, the snapshot widgets read, command tracking, widget buttons
IoniqTests/     unit tests (Swift Testing)
```

## Credits

- [BetterBlueKit](https://github.com/schmidtwmark/BetterBlueKit) by Mark Schmidt (MIT license).
- The car render is © Hyundai Motor America.
- IONIQ and Bluelink are trademarks of Hyundai.

## License

[MIT](LICENSE)

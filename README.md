# MacFan

A lightweight macOS menu bar app for monitoring temperatures and controlling your Mac's fans. It lives quietly in your menu bar, gives you clear at-a-glance readings, and hands control back to macOS automatically if anything ever goes wrong.

<p align="center">
  <img src="docs/screenshots/popover-overview.png" width="380" alt="MacFan main popover showing temperatures, presets, and dual fan speeds" />
  &nbsp;&nbsp;
  <img src="docs/screenshots/fan-curve-editor.png" width="380" alt="MacFan curve editor with Breeze preset and custom minimum RPM floor" />
</p>

## Why MacFan?

macOS usually waits until things get pretty hot before spinning up the fans. MacFan lets you keep an eye on your sensors and nudge cooling earlier—with simple presets when you don't want to think about it, and per-fan curves when you do.

## What You Get

- **At-a-glance temps:** Track `Chip`, `CPU`, `GPU`, or the `Hottest` sensor, with a recent trend graph and an expandable list of every sensor your Mac reports.
- **Simple presets:**
  - **Auto** — Quiet, fully managed by macOS.
  - **Cool** — Starts ramping earlier (`45°C → 75°C`, ~25% RPM floor).
  - **Breeze** — Stronger airflow that ramps fast (`40°C → 70°C`, ~40% RPM floor).
  - **Max** — Full cooling power.
  - **Custom** — Dial in `Auto`, `Fixed`, or `Curve` per fan.
- **Smooth fan curves:** Built-in hysteresis and rate-limited step-downs stop your fans from pulsing every time the temperature shifts by half a degree.
- **Menu bar customization:** Show `Dial & Temp`, `Temp Only`, `Speed Only`, or `Icon Only`, in `°C` or `°F`, polled every `1s`, `2s`, or `5s`.
- **Preview Mode (Fanless):** On a MacBook Air or testing without hardware fans? Turn on Preview Mode in Settings to explore the UI and curves with simulated fans.
- **Built-in safety:** A small privileged helper daemon (`MacFanHelper`) handles SMC fan writes. If the main app stops sending heartbeats for more than 15 seconds, the daemon automatically restores all fans to macOS Auto.

## Screenshots

| Menu Bar & Popover | Settings |
| :---: | :---: |
| <img src="docs/screenshots/menu-bar-popover.png" width="360" alt="MacFan menu bar dial and popover" /> | <img src="docs/screenshots/settings.png" width="360" alt="MacFan settings window" /> |

## Requirements

- **macOS 14.0 (Sonoma)** or later
- **Xcode** with **Swift 6.0** (to build from source)

## Getting Started

1. **Open the project**
   ```bash
   open MacFan.xcodeproj
   ```
2. **Choose your signing team**
   In Xcode, select the `MacFan` and `MacFanHelper` targets and set your own Development Team under **Signing & Capabilities**.
3. **Build and run**
   Select the `MacFan` scheme and press **Cmd + R**. The app will appear in your menu bar.
4. **Enable the fan control daemon** *(first time only)*
   Open **Settings** from the bottom of the popover. If the daemon isn't ready yet, click **Repair** to install/approve `MacFanHelper`. Once it shows `READY`, presets and custom curves will take effect.

> **Tip:** On a fanless Mac, toggle **Preview Mode (Fanless)** in Settings to try out the controls safely.

## Running Tests

You can run the test suite from Xcode (**Cmd + U**) or from the terminal:

```bash
xcodebuild test -project MacFan.xcodeproj -scheme MacFan
```

## Project Structure

```text
MacFan/         Menu bar app, SwiftUI views, engine, and helper manager
MacFanCore/     Shared SMC client, IOHID thermal reader, snapshots, and curve math
MacFanHelper/   Privileged XPC daemon with 15s heartbeat watchdog
MacFanTests/    Unit tests for curves, engine, SMC parsing, and render policy
docs/           README screenshots
```

## How It Works

1. **MacFan** reads temperatures from Apple's IOHID thermal sensors and SMC keys.
2. When you pick a preset or custom curve, **MacFanCore** calculates the target RPM (with hysteresis and smooth step-downs so fans stay steady).
3. **MacFan** sends the target RPM over XPC to **MacFanHelper**, which runs with the privileges needed to write to the SMC.
4. **MacFan** sends regular heartbeats to the helper. If you quit or the app crashes, the helper waits briefly and hands control straight back to macOS.

---

Built by **Cilyde Studios** (`CILYDE.`). Released under the [MIT License](LICENSE).

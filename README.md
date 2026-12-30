# Grain

A calm, tactile goal tracker for macOS. Your month is a glass jar on a wooden desk: every goal you complete drops a small keepsake into it. When the month ends you seal the jar, and it takes its place on the shelf beside the months before it.

Grain is inspired by the Harada Method, created by Takashi Harada, and its Mandala chart: one big ambition broken into small weekly and daily habits you can actually keep.

## Features

- **Today and Week goals.** Daily tasks and weekly goals with a times-per-week target. Weeks run Monday to Sunday and reset on their own; changing a target never undoes what you already did.
- **Vague goals made concrete.** Type "Read more" and a quiet hint offers a size, like "Read 15 pages". **Break down a goal** turns something broad into one small weekly step with two short questions. It's plain word matching on your Mac: no AI service, no network.
- **A small window for the corner.** Press ⇧⌘M to shrink Grain to the jar and your next goal, and leave it open while you work.
- **Monthly glass jars.** Each completion drops a charm in the color of its pillar (Projects, Fitness, Academic, Creative) and settles with real physics.
- **Sealed jars on the shelf.** Sealing freezes the month as an immutable snapshot. Click a shelf jar to see its tasks by pillar in one bar and a grouped list of what you did, with how many times.
- **A look back each month.** Once the jar is sealed, a short brief shows how each weekly goal went. If one kept slipping, it suggests a smaller target, because slow progress beats none. Nothing changes unless you say so.
- **Totals by pillar.** Click the task counter under the jar to see how much you've done in each pillar, this month and all time.
- **A small shop.** Earn coins by keeping your goals and spend them on desk finishes, jar styles and seasonal window views.
- **Foley sound.** Soft glass tinks, cork pops and pencil strokes, all easy to mute.

## Requirements

macOS 15.0 or later. Universal app: runs natively on Apple Silicon and Intel Macs.

## Installation

Grain is not notarized by Apple yet, so macOS will block it the first time. To install:

1. Download `Grain.zip` from the [latest release](../../releases/latest) and double-click it to unzip.
2. Drag `Grain.app` into your **Applications** folder.
3. Clear the download quarantine, using either option:
   - **Terminal (fastest):** run
     ```bash
     xattr -cr /Applications/Grain.app
     ```
     then open Grain normally.
   - **System Settings:** open Grain once and dismiss the warning, then go to **System Settings > Privacy & Security**, scroll down and click **Open Anyway** next to the message about Grain.

You only need to do this once. After that, choose **Grain > Check for Updates…** (versions 1.2 and earlier have to be replaced by hand).

## Building from source

Requirements: Xcode 26 or later. Sparkle is fetched automatically through Swift Package Manager.

1. Clone the repository and open `Grain.xcodeproj`.
2. In the Grain target's **Signing & Capabilities**, choose your own team, or **Sign to Run Locally**.
3. Press **Run**.

Or from the command line:

```bash
xcodebuild -project Grain.xcodeproj -scheme Grain -configuration Release \
  -destination 'generic/platform=macOS' build
```

The Debug configuration uses a separate bundle ID (`robinliu.Grain.debug`), so development builds never touch your real jars.

## Privacy

Your goals stay on your Mac. Grain only goes online to look for updates, and asks before it does so on its own. There are no accounts, no analytics and no tracking. Your goals and jars are saved in a single file inside the app's sandbox:

```
~/Library/Containers/robinliu.Grain/Data/Library/Application Support/Grain/state.json
```

## Credits

Grain uses 3D models, textures and sounds by other creators under CC BY 4.0, CC0 and similar licenses. The full list, with links and licenses, is in [CREDITS.md](CREDITS.md) and inside the app under **Grain > Credits…** (`Grain/CreditsView.swift`).

© 2026 Robin Liu

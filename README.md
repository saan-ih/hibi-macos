# Hibi (`hibi. 日々`)

A calm, offline-first macOS personal workspace built with native **SwiftUI**, **SwiftData**, and **Liquid Glass** (macOS 26+).

## Features

- **Today** — Daily habit checklist with time-of-day grouping (*Morning*, *Afternoon*, *Evening*), daily intention bar, mood check-in, and streak-preserving Rest Days.
- **Habits** — Custom symbols, color tags, weekday schedules, reordering, archiving, and local notifications.
- **Journey** — Habit streaks, 7/30/365-day completion heatmaps, milestone badges, and weekly focus/journal summaries.
- **Focus** — Pomodoro & Flowmodoro (count-up) timer, offline ambient soundscape synthesizer (*Warm Noise*, *Soft Rain*), and a MacBook notch **Dynamic Island** pill.
- **Teleprompter** — Adjustable WPM script scroller on the Dynamic Island right below your MacBook camera.
- **Calendar** — Monthly grid, timed and all-day events, focus time-blocking, and `.ics` export.
- **Journal** — Two-pane rich-text notes with formatting toolbar, smart clipboard paste (`⌘V` / `⌘⇧V`), inline images, `#tags`, `[[Wiki Links]]`, templates, Typewriter mode, Zen mode (`⌘⇧F`), and Markdown/PDF export.
- **macOS Native** — Command Palette (`⌘K`), floating Quick Capture (`⌘⇧Space`), menu bar live timer & scratchpad, JSON/CSV backup & restore, and optional folder auto-backup.

## Requirements

- macOS 26.0 or later
- Xcode 26+ (Swift 6)
- Zero external dependencies — 100% native Apple frameworks

## Build & Run

1. Open `Hibi.xcodeproj` in Xcode and run the **Hibi** scheme on **My Mac**, or build from the terminal:
   ```bash
   bash scripts/preflight.sh
   bash scripts/build.sh
   open dist/Hibi.app
   ```
2. Run unit tests:
   ```bash
   xcodebuild -project Hibi.xcodeproj -scheme Hibi -configuration Debug -destination 'platform=macOS' -only-testing:HibiTests test
   ```

## License

MIT © [Ihsaan Want](https://ihsaanwant.in)

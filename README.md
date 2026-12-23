# HomeBase

A see-through dashboard that floats over your Mac desktop. One shortcut clears
the screen and shows your day; press it again and your windows come back.

![HomeBase with to-dos, notes, today's calendar and projects](docs/screenshot.png)

- **To-dos** that carry over: unfinished tasks return the next day to keep, reschedule or drop
- **Projects** split into work and personal, each with its own tasks and notes; add a task to today's list when it needs doing
- **Goals**, short and long term in one view; send a step to today's list, or let a goal follow a project
- **Today's events** from Apple Calendar, read only
- **Notes and a daily quote** to see every morning; drag notes around and resize them
- **Your layout:** drag a card by its title to move it, or by its corner to resize it

Built with SwiftUI and AppKit, with no third-party dependencies.

## Shortcuts

| Shortcut | What it does |
| --- | --- |
| ⌃⌥H | Clears the screen and opens HomeBase; press again to close it and bring your windows back |
| ⌃⌥N | Quick add: save a task from any app |
| Esc | Leaves a text field, then closes HomeBase |

You can also open it from the Dock or the house icon in the menu bar. It opens
by itself the first time you unlock your Mac each day (from 4 am).

## Build

Needs macOS 15 or later and Xcode.

```bash
./Scripts/build.sh --install
```

This puts HomeBase in `~/Applications`. An installed copy turns on "Open at
login" the first time it runs; you can change that in its settings.

Run the tests with `swift test`.

## Your data

Everything stays on your Mac, in
`~/Library/Application Support/HomeBase/homebase.json`. HomeBase makes no network
requests and has no accounts or analytics.

Calendar access is optional. HomeBase asks only when you click Connect Calendar,
and it never changes or saves your events. You can turn access off in System
Settings > Privacy & Security > Calendars.

To try things without touching your own data or calendar, set `HOMEBASE_DATA` to
another folder. Sample events are then read from `calendar.json` in that folder.

## Code

- `Sources/HomeBaseCore`: data model, saving, carryover, quote rotation and layout
- `Sources/HomeBase`: overlay window, shortcuts, quick add, calendar and interface

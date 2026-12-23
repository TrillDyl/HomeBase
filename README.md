# HomeBase

A see-through dashboard that floats over your Mac desktop: to-dos, work and
personal projects, notes and a daily quote.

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
`~/Library/Application Support/HomeBase/homebase.json`. To try things without
touching it, set `HOMEBASE_DATA` to another folder.

## Code

- `Sources/HomeBaseCore`: data model, saving, carryover and quote rotation
- `Sources/HomeBase`: overlay window, shortcuts, quick add and interface

## Later

- Today's calendar

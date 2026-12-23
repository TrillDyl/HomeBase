# HomeBase

A see-through dashboard that floats over your Mac desktop. One shortcut clears
the screen and shows your day; press it again and your windows come back.

![HomeBase with to-dos, notes, today's calendar and projects](docs/screenshot.png)

- **To-dos** that carry over: unfinished tasks return the next day to keep, reschedule or drop
- **Projects** split into work and personal, each with its own tasks and notes; add a task to today's list when it needs doing
- **Goals**, short and long term in one view; send a step to today's list, or let a goal follow a project
- **Today's events** from Apple Calendar, read only
- **Notes and a daily quote** to see every morning; drag notes around and resize them
- **Works with Claude:** ask Claude to add or change tasks, projects, goals and notes, and see it on the dashboard right away
- **Pictures you love**, spread over the dashboard the first time you open it each day; click or type and they tuck into a small pile. Add some in settings; without any, nothing shows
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

## Use it with Claude

HomeBase includes an MCP server, so Claude can read and change your dashboard.
It runs on your Mac and only while Claude is using it.

**Claude Code**

```bash
claude mcp add --scope user homebase -- ~/Applications/HomeBase.app/Contents/MacOS/homebase-mcp
```

**Claude desktop app:** open Settings > Developer > Edit Config, add this with
your own user name, then restart Claude.

```json
{
  "mcpServers": {
    "homebase": {
      "command": "/Users/YOU/Applications/HomeBase.app/Contents/MacOS/homebase-mcp"
    }
  }
}
```

Then ask for things like "add a task to my Portal project" or "what's on my list
today?". Project tasks go on the to-do list only when you ask. The server can't
be reached from Claude on the web or your phone, and it can't see your calendar.

## Your data

Everything stays on your Mac, in
`~/Library/Application Support/HomeBase/homebase.json`. Copies of pictures you
add go in the `Pictures` folder beside it. HomeBase makes no network
requests and has no accounts or analytics. If you connect Claude, whatever it
reads from your dashboard becomes part of that conversation and is sent to
Anthropic.

Calendar access is optional. HomeBase asks only when you click Connect Calendar,
and it never changes or saves your events. You can turn access off in System
Settings > Privacy & Security > Calendars.

To try things without touching your own data or calendar, set `HOMEBASE_DATA` to
another folder. Sample events are then read from `calendar.json` in that folder.

## Code

- `Sources/HomeBaseCore`: data model, saving, carryover, quote rotation, pictures and layout
- `Sources/HomeBaseMCP`: the MCP server and its tools; `Sources/homebase-mcp` starts it
- `Sources/HomeBase`: overlay window, shortcuts, quick add, calendar and interface

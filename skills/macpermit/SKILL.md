---
name: macpermit
description: Use when a Mac's owner asks to see, turn on or turn off an app's Accessibility (辅助功能) or Screen Recording (录屏) permission, or a task stops because an app lacks one, instead of clicking through System Settings or touching TCC.db.
---

# macpermit

Run `macpermit --help` first: it is the manual, and its only copy. Run `macpermit <command> --help` before a command's first run, and `macpermit doctor` first on a new host.

Full Accessibility lets an app read and change everything its owner has. Turn it on only for an app the owner named, after `on <app> --accessibility --dry-run` and a look at who signed it.

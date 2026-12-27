---
name: macpermit
description: Use when a Mac app needs its Accessibility (辅助功能) or Screen Recording (录屏) permission seen, turned on or turned off.
---

# macpermit

Run `macpermit --help` first: it is the manual, and its only copy. Run `macpermit <command> --help` before a command's first run, and `macpermit doctor` first on a new host.

Use `macpermit` when the owner asks to check or change a permission. If a missing permission blocks a task, run `macpermit status <app>`. Don't click through System Settings or touch `TCC.db`.

Full Accessibility lets an app read and change everything its owner has. Turn it on only for an app the owner named, after `on <app> --accessibility --dry-run` and a look at who signed it.

# The password goes from a configured command to Cua Driver's stdin

System Settings asks for the password of whoever changes an Accessibility entry, and nobody is at the screen. The tool is for anyone: it holds no password and no default source. Its user configures a command that prints it, and with none it answers no question; the tool runs it only once the question on screen is known.

`cua-driver call <tool>` reads its JSON from stdin when none is on its command line, so the password goes through a pipe: from that command to the tool, from the tool to `cua-driver`, from there over its private socket. Argv and environment, which `ps` shows, never hold it. Measured on Cua Driver 0.86.0 with a marker typed in a window of ours: it reached the secure field whole, and neither the driver's answer, its directories nor macOS's log held it. The answer counts the letters, so it is not relayed.

The pasteboard was the other way. It is worse: every app may read it, clipboard histories and other devices do, and what was on it must be put back.

A driver that records keeps each call's arguments, so the tool refuses to begin while it records, and asks again right before it types.

The password is sent on at most once in a question, and only into one that System Settings itself shows, that names this app and what this run began, but for the one choice below. A password refused once is not tried again.

It is typed four letters at a time, as the driver may run out of time in the middle (`type_text_incomplete`). The field shows a dot for each letter, so each piece is looked for before the next; the count stays in memory and is never told. A field that took a part is emptied, and the emptying read back, before one more try; where that cannot be proved the question is cancelled, not sent on.

macOS may ask before any change of the page: "Privacy & Security is trying to modify your system settings". Its words are of the right `system.preferences` and are the same for every change, so they can name neither the app nor the action. It is known, cancelled where this run raised it, and does not get the password.

Without it no new app gets into the Screen Recording list, so the tool's user may choose otherwise, by a key of its own beside the source, named after the risk: `password_may_approve_an_unnamed_change`. The risk is another program's change of the page, asked for in the same moment. The key opens that question only to add an app to Screen Recording, right after this run's own `Add`, and once a run; `settings/rules.mbt` proves it. It is no flag, as an agent would add a flag by itself.

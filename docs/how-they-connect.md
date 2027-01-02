# What the tools hand over

The files and commands behind the arrows in the [diagrams](../README.md#how-they-connect). Each tool works without the others.

| From | To | What | How | Without the other tool |
|---|---|---|---|---|
| Pinpoint | Lineup | Notes as a task, with pictures | `Lineup add --attach` | Copy the notes and paste them into Claude |
| Topside | Lineup | Work for the night | `Lineup add --tonight` | The Tonight page asks you to build Lineup |
| Lineup | Topside | How each task went | `tasks/<id>/task.json` | Look at the list in Lineup |
| Paperwork | Topside | An invoice or a part of your profile that needs you | `needs.json` | macOS shows the notes |
| Topside | Paperwork | The page to open | `paperwork://invoices` or `paperwork://profile` | Nothing to open |
| Paperwork | Topside | Your phone number, PAN, bank account number and address, for the check before a push | `details.json` | The check looks for everything else |

The files are in `~/Library/Application Support/Lineup` and `~/Library/Application Support/Paperwork`. Pinpoint and Topside find Lineup through `command-path` in its folder. The hand-overs stay on this Mac. What a task says goes to Claude or Codex once it runs.

Claude Code and Codex work with all four. Antigravity works with Topside, which shows its sessions and limits. Lineup and Paperwork don't use it.

The diagrams are `tools-map.svg` and `tools-steps.svg` in this folder.

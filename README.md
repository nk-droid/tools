# Tools

Small tools I build for myself. Each one has its own folder and README, and works without the others.

This is a day with all four:

![One day with all four tools. Three notes on a shop page go from Pinpoint to Lineup, Claude makes the changes, and the page shows them. Topside shows the sessions and limits of Claude, Codex and Antigravity, a command is allowed there, and before a push it finds a phone number it knows from Paperwork. In the evening 4.5 new hours go on an invoice, which is saved and sent. At night Lineup does what was ticked in Topside, and in the morning a refused command is allowed. Then a project that outgrew its text gets a new one on the whole profile](docs/demo.gif)

| Tool | What it does | Start it |
|---|---|---|
| <img src="topside/docs/icon.png" width="44" alt=""><br>[Topside](topside/README.md) | A Mac app in the notch: Claude Code, Codex and Antigravity sessions and limits, what got done and isn't pushed yet, what could go on tonight, what keeps this Mac busy, and subscriptions | `open topside/dist/Topside.app` |
| <img src="lineup/docs/icon.png" width="44" alt=""><br>[Lineup](lineup/README.md) | A task list for Claude Code and Codex in the menu bar. It runs the tasks one by one, waits for usage limits, and stops when something needs me. At night it goes on with what I ticked in Topside | `open lineup/dist/Lineup.app` |
| <img src="pinpoint/docs/icon.png" width="44" alt=""><br>[Pinpoint](pinpoint/README.md) | Notes on web pages, in Chrome. Click a spot, type what should change, and hand all notes to Claude or Lineup with pictures | Control + Shift + N in Chrome, after `pinpoint/setup.sh` |
| <img src="paperwork/docs/icon.png" width="44" alt=""><br>[Paperwork](paperwork/README.md) | Finds jobs and prepares applications, makes invoices from what I really worked on, and keeps my portfolio, resumes, LinkedIn text and GitHub profile in step, with a preview of each. It also says when a project has outgrown its text | `open -a Paperwork`, after `paperwork/build.sh --install` |

If a tool isn't built yet, or its code has changed, run the build command in its README first.

## How they connect

![The tools on a Mac. Pinpoint in Chrome gives Lineup notes as a task. Topside in the notch gives Lineup work for the night and hears how it went. Paperwork tells Topside what needs you, and makes the invoice and the texts of the profile. Claude Code and Codex do the tasks, and Topside also shows the sessions and limits of Antigravity](docs/tools-map.png)

What you can do with them. The blue steps are yours:

![Fix a checkout page: you pin three notes on it in Pinpoint, Lineup has Claude or Codex make all three changes, and says when it is done. Work at night: you tick what is open in Topside, Lineup does it overnight, and Topside says how it went. Send an invoice: Paperwork counts your hours, Topside tells you, and you check it and send it. Update your profile: Paperwork spots an old text, Topside tells you, and you approve the text Claude wrote](docs/tools-steps.png)

[What is handed over](docs/how-they-connect.md) lists the files and commands behind the arrows.

## Adding a tool

1. Make a folder here, named after the tool in lowercase.
2. Give it a README that says what it does, how to start it, where it keeps its data, and what it can't do yet.
3. Make one command build and test it, like `./build.sh` in Topside, Lineup and Paperwork.
4. Keep personal data and passwords out of the folder. On a Mac, `~/Library/Application Support/<Tool>` is the place for data.
5. Give it an icon: `Resources/AppIcon.icns` for a Mac app, and `docs/icon.png` for the READMEs.
6. Add a row to the table above.

# Tools

Small tools I build for myself. Each one has its own folder and README, and works without the others.

| Tool | What it does | Start it |
|---|---|---|
| <img src="topside/docs/icon.png" width="44" alt=""><br>[Topside](topside/README.md) | A Mac app in the notch: Claude Code, Codex and Antigravity sessions and limits, what got done and isn't pushed yet, what could go on tonight, what this Mac is running, and subscriptions | `open topside/dist/Topside.app` |
| <img src="lineup/docs/icon.png" width="44" alt=""><br>[Lineup](lineup/README.md) | A task list for Claude Code and Codex in the menu bar. It runs the tasks one by one, waits for usage limits, and stops when something needs me. At night it goes on with what I ticked in Topside | `open lineup/dist/Lineup.app` |
| <img src="pinpoint/docs/icon.png" width="44" alt=""><br>[Pinpoint](pinpoint/README.md) | Notes on web pages, in Chrome. Click a spot, type what should change, and hand all notes to Claude or Lineup with pictures | Control + Shift + N in Chrome, after `pinpoint/setup.sh` |
| <img src="paperwork/docs/icon.png" width="44" alt=""><br>[Paperwork](paperwork/README.md) | Finds jobs and prepares applications, makes invoices from what I really worked on, and keeps my portfolio, resumes, LinkedIn text and GitHub profile in step, with a preview of each. It also says when a project has outgrown its text | `open -a Paperwork`, after `paperwork/build.sh --install` |

If a tool isn't built yet, or its code has changed, run the build command in its README first.

## Adding a tool

1. Make a folder here, named after the tool in lowercase.
2. Give it a README that says what it does, how to start it, where it keeps its data, and what it can't do yet.
3. Make one command build and test it, like `./build.sh` in Topside, Lineup and Paperwork.
4. Keep personal data and passwords out of the folder. On a Mac, `~/Library/Application Support/<Tool>` is the place for data.
5. Give it an icon: `Resources/AppIcon.icns` for a Mac app, and `docs/icon.png` for the READMEs.
6. Add a row to the table above.

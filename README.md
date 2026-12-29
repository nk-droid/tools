# Tools

Small tools I build for myself. Each one has its own folder and README, and works without the others.

| Tool | What it does | Start it |
|---|---|---|
| [Topside](topside/README.md) | A Mac app in the notch: Claude Code and Codex sessions and limits, what got done, what this Mac is running, and subscriptions | `open topside/dist/Topside.app` |

If a tool isn't built yet, or its code has changed, run the build command in its README first.

## Adding a tool

1. Make a folder here, named after the tool in lowercase.
2. Give it a README that says what it does, how to start it, where it keeps its data, and what it can't do yet.
3. Make one command build and test it, like `./build.sh` in Topside.
4. Keep personal data and passwords out of the folder. On a Mac, `~/Library/Application Support/<Tool>` is the place for data.
5. Add a row to the table above.

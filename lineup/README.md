<img src="docs/icon.png" width="80" alt="">

# Lineup

**A task list for Claude Code and Codex.** Write down what should be done, press Start, and Lineup works through the list, each task in its own session in the right project folder. When a usage limit is nearly used up it waits, and goes on when the limit is back. It never does anything that needs your permission: it stops there and tells you.

![A task for Codex is added and dragged to the top. Another one waits until a refused command is allowed, and then until the Claude limit is back. A result and the settings are opened. At night, three tasks from Topside run one after the other](docs/lineup.gif)

<sub>Drawn with made-up tasks.</sub>

## Start it

```bash
./build.sh                   # runs the tests, then builds the app
open dist/Lineup.app
```

It needs Apple's command line tools (`xcode-select --install`) and Claude Code or Codex, already logged in. It has only been tried on macOS 27.

Lineup sits in the menu bar. The first time, the list is paused: nothing runs until you press **Start**. It only works while the app is open, so **Open at login** in the settings is worth turning on.

## Use it

Click the menu bar icon or press **Control + Option + L**. Write the task, choose the folder, Claude or Codex, and how much it may do, and press Return. Lineup remembers the choices for the next task.

| It may | Claude | Codex |
|---|---|---|
| **Careful** | Edit files, and run only what your Claude settings already allow | Edit files and run commands in the folder, without network access |
| **Auto** | Also run what Claude's own check finds safe. The rest is refused | Also take steps outside the folder that Codex's own review finds safe |

There is nothing stronger than Auto.

| On the list | What it means | What you can do |
|---|---|---|
| **Needs you** | Something was refused or went wrong, or the folder isn't allowed yet | Read what it wanted to do, then allow exactly that, continue, open the session or skip it |
| **Running** | One task at a time, with what it is doing now | Stop it |
| **Waiting** | In this order. A task waits behind an earlier one for the same folder that needs you | Drag to reorder, remove, skip the one in front |
| **Done** | The result in one line, with files, commits and time | Open it for the full result and the session |

**Pause** starts nothing new and lets the running task finish. The line at the top always says what the list is waiting for, and until when.

### Keys

| Key | What it does |
|---|---|
| Return | Add the task, or open the picked row |
| Shift + Return | New line |
| Tab | Go through the choices and buttons. Left and right change a choice |
| Up, down | Pick a row |
| Option + up, down | Move a waiting task |
| Delete | Remove a waiting or finished task |
| Command + comma | Settings |
| Escape | Back, then close |

### From other tools

```bash
Lineup add --in ~/code/storefront --with claude --title "Fix the tests" --file task.txt
Lineup status --json
```

`Lineup` is the program inside the app. Its full path is in `~/Library/Application Support/Lineup/command-path`. A task for a folder you haven't allowed yet waits under Needs you.

**Tonight** in [Topside](../topside) uses this too. It adds tasks with `--tonight`: they run although the list is paused, and they can't push or publish.

## Your data

- The list is in `~/Library/Application Support/Lineup`. The sessions are in the history of Claude Code and Codex, like any other.
- Lineup makes no network requests and never sees a login. It starts the `claude` and `codex` programs on this Mac, and asks them how much of your limits is left.
- It only starts tasks in folders you chose, in the list or for a night in Topside. You can take one off again in the settings.

## What it can't do yet

- Work while the Mac sleeps. It keeps the Mac awake while a task runs, but **closing the lid pauses everything**.
- Run two tasks at once.
- Notice what Codex's sandbox blocked. Codex doesn't report it, so such a task ends as Done, and its result says what didn't work.
- Allow a single refused action for Codex, or a refused file change. Open the session for those.
- Open a Codex session directly. It opens the project window, and **Copy command** has the rest.

## More

[How it works, in detail](docs/details.md):
[permissions](docs/details.md#permissions),
[allowing a refused action](docs/details.md#allowing-a-refused-action),
[limits](docs/details.md#limits),
[what goes first](docs/details.md#what-goes-first),
[when something goes wrong](docs/details.md#when-something-goes-wrong),
[the command line](docs/details.md#the-command-line),
[the data folder](docs/details.md#the-data-folder),
[known gaps](docs/details.md#known-gaps) and
[checking it](docs/details.md#checking-it).

Lineup is one of my [tools](../README.md).

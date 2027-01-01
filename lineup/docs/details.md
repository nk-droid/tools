# Lineup in detail

What each part does exactly, and what it can't do. For a quick look, see the [README](../README.md).

- [How a task runs](#how-a-task-runs)
- [Folders](#folders)
- [Permissions](#permissions)
- [Allowing a refused action](#allowing-a-refused-action)
- [Limits](#limits)
- [What goes first](#what-goes-first)
- [When something goes wrong](#when-something-goes-wrong)
- [Quitting, crashes and sleep](#quitting-crashes-and-sleep)
- [Notifications](#notifications)
- [Opening a session](#opening-a-session)
- [The command line](#the-command-line)
- [The data folder](#the-data-folder)
- [Known gaps](#known-gaps)
- [Checking it](#checking-it)

## How a task runs

Lineup starts `claude -p` or `codex exec` in the project folder, as a process of its own. The task goes in on standard input, never as an argument, so it doesn't show up in the list of running programs. The output goes to a file that Lineup follows, which is where "Editing filters.ts" comes from.

- **The programs:** Claude is the first `claude` in the PATH a Terminal window would have. For Codex, Lineup takes the newest of those in the PATH and the one inside the VS Code extension, because an older one may not know the current models.
- **Files and commits:** Lineup looks at git before the first run and after each one. Changes that were there before don't count. If you work in the same folder meanwhile, your changes are counted too. Outside a git repository nothing is shown.
- **Time:** Only time while the Mac is awake counts. A task that takes longer than the time in the settings (2 hours at first) is stopped and waits for you. Continue gives it the full time again.
- **Stop:** Asks the task and everything it started to end. What is still there after 5 seconds is ended.

## Folders

Choosing a folder in the panel allows it. A task from the command line for any other folder waits under Needs you with **Allow this folder**, and never starts before that. The settings list all allowed folders. When you remove one, tasks waiting there need you again.

- Only that exact folder counts, not the folders inside it. Links are followed first, so a link can't lead somewhere else.
- Your home folder, the whole disk, system folders, app settings, and folders like Documents or Downloads as a whole can't be chosen.
- Lineup checks again right before each start. If the folder is gone or now leads somewhere else, the task needs you.

## Permissions

| | Claude | Codex |
|---|---|---|
| **Careful** | `--permission-mode acceptEdits` | `-s workspace-write`, approvals off |
| **Auto** | `--permission-mode auto` | `--approve-for-me` |

- **Claude, Careful:** edits files in the folder and runs what your own Claude settings allow. Anything that would ask is refused, and the task ends under Needs you.
- **Claude, Auto:** Claude's own check looks at each command, runs the safe ones and refuses the rest.
- **Codex, Careful:** commands run in Codex's sandbox: they can only write in the folder and to temporary files, and have no network. A command that fails because of that isn't reported as refused, so the task ends as Done, and its result says what didn't work. Your own Codex settings may let a command leave the sandbox after a review. Careful turns that off for these tasks.
- **Codex, Auto:** when a step doesn't work inside the sandbox, Codex's review decides whether it may run outside.

Your own rules, hooks and instruction files apply as they do in Terminal. No argument that skips permissions exists in Lineup.

Orbit's two hooks that wait for an answer from another device step aside for these tasks (`ORBIT_REMOTE_RUN` is set). Otherwise each finished session would stay open for up to 30 minutes while you are away, and the list would stand still. If another Stop hook takes long, the running task says so.

## Allowing a refused action

When something was refused, the task shows exactly what it wanted to do. **Allow these and continue** goes on in the same session with those actions allowed, word for word:

- Claude's own rules would match more than you see. A rule for `npm test` also allows `npm test > file`. So Lineup doesn't use them. Instead, Claude asks Lineup before each action (a `PreToolUse` hook that only this task gets), and Lineup says yes only if the action is the same down to the last character and in the task's folder. In all other cases it says nothing, and the normal rules decide.
- A command's description and time limit, and the question Claude has about a web page, may differ, because they don't change what is done.
- The yes counts for the rest of this task, not for others. Your own deny rules still win.
- Some actions have no such button: file changes, commands with hidden characters or more than 3,000 characters, what your own settings block, and everything from Codex, which has no way to allow a single command. If only some can be allowed, the button says so: **Allow 1 of 2 and continue**.

## Limits

Before each task Lineup asks the program how much of its limits is left. That uses no model and no usage. If less is left than the settings keep for you (10% of the 5-hour limit and 5% of the weekly one at first), the list waits until the limit starts over. Claude and Codex are looked at separately, so one can go on while the other waits.

- **A limit runs out during a task:** the task waits for the reset, then goes on in the same session.
- **Nobody says when the limit is back:** it tries again after 15 minutes, then 30, then every hour.
- **The limits can't be read:** the line on top says so, and the list goes on. If a task then hits a limit, the two rules above apply.

A task that is already running isn't stopped when it goes below what is kept for you.

## What goes first

The list is worked through from the top. Passed over are tasks that wait for a limit or another try, and:

- **Behind one that needs you:** later tasks for the same folder wait, because they may build on it. **Skip** lets them go on. Tasks for other folders aren't affected.
- **Behind one that is half done:** when a task waits for a limit in the middle, no other task touches its folder until it is done, whichever program it uses.

## Tasks for the night

Topside adds these with `--tonight`. They differ from the rest of the list:

- They start although the list is paused. The rest stays paused.
- Their folder counts as allowed, for that task only. Folders that are never fine, such as your whole home folder, still aren't.
- Claude can't run `git push`, `gh`, or `npm`, `pnpm` and `yarn publish`. Once you allow a refused action of the task yourself, that no longer applies. Codex has no such list. In Careful its commands have no network.
- One that needs you doesn't hold up others in the same folder.
- The Mac stays awake while one is waiting, also for a limit that resets within 8 hours.
- Lineup sends no notifications for them. Topside tells you in the morning.

While any of them waits or runs, the switch says **Pause**, and that stops them too. **Start** lets them go on, with the rest of the list.

## When something goes wrong

| What happened | What Lineup does |
|---|---|
| An action was refused | Needs you, with what it wanted to do |
| A connection problem or a busy server | Tries again after 1 minute and after 5 minutes, then needs you |
| A limit is used up | Waits for the reset, then goes on |
| Not logged in | Needs you, with what to run in Terminal |
| The model can't be used | Needs you, with the reason |
| Any other error | Needs you, with the first line of the error |
| Took too long, stopped or interrupted | Needs you, with Continue |

Continue and Try again go on in the same session if there is one.

## Quitting, crashes and sleep

- **Quit or crash:** a running task carries on. When Lineup opens again it follows the same run, or reads the result if the task ended meanwhile. It recognizes the process by its number and start time. Nothing new starts while Lineup is closed.
- **The Mac restarted:** the task is under Needs you as interrupted, with Continue.
- **Sleep:** Lineup keeps the Mac from falling asleep by itself while a task runs or a [task for the night](#tasks-for-the-night) waits, and only then. **Closing the lid still puts it to sleep and pauses everything.** After quitting Lineup, nothing keeps the Mac awake for a task that carries on. A list that waits for a limit overnight goes on when the Mac wakes up.

## Notifications

There are two: a task needs you, and the list is finished. Tasks for the night send none. If the last task needs you, only that one comes, and none when you stopped a task yourself. macOS asks for permission the first time you press Start.

## Opening a session

**Open session** brings up the VS Code window for the project. For Claude it then asks the extension to show the session. That request goes to the window in front, so it comes a moment later, and up to 4 seconds later if the window had to be opened. For Codex there is no link that is known to work, so only the window opens.

**Copy command** copies the line that goes on with the session in Terminal. It works for both, and is the only button if VS Code isn't installed.

## The command line

```
Lineup add --in <folder> --with claude|codex --title <short title> --file <text file> [--attach <folder>] [--may careful|auto] [--tonight]
Lineup status --json
```

- **add** prints one line, `{"id":"…","state":"waiting"}`, or `"needs-folder"` if the folder isn't allowed yet. If something is wrong it prints one sentence to standard error and ends with 1. Without `--file` the text comes from standard input, up to 1 MB. 
- **--may** says what the task may do, as in [Permissions](#permissions). Without it a task is Careful.
- **--tonight** is for tasks someone chose for one night. See [Tasks for the night](#tasks-for-the-night).
- **--attach** copies a folder next to the task, up to 200 MB and 2,000 files, without links in it. Wherever the text mentions that folder, it then points to the copy.
- **status** prints `{"running":false,"waiting":2,"needsYou":1,"done":4}`. `running` means that a task runs right now.

Both work whether or not the app is open. `allow-check` is the check behind [Allow these and continue](#allowing-a-refused-action).

## The data folder

`~/Library/Application Support/Lineup`, readable only by you:

| File | What is in it |
|---|---|
| `settings.json` | The settings, the allowed folders, and whether the list is started |
| `tasks/<id>/request.json` | The task as it was added. Never changes |
| `tasks/<id>/task.json` | Where it stands, and its result |
| `tasks/<id>/run-1.jsonl` and others | Input, output and process number of each run. Removed a day after the task is done |
| `tasks/<id>/files` | Attached files |
| `inbox` | Tasks from the command line that the app hasn't taken in yet |
| `damaged` | Copies of files that couldn't be read |
| `command-path` | Where the command line is |

A file is written next to the old one and then put in its place, so a crash leaves one or the other. The command line only adds finished folders to `inbox`, and only the app writes everything else, so the two can't get in each other's way. If a task's file is damaged, the task is put together again from `request.json` and waits for you.

Removing a task removes its folder. The sessions stay in the history of Claude Code and Codex.

## Known gaps

- Only tried on macOS 27, with Claude Code 2.1.358 and Codex 0.180.0.
- The link that opens a Claude session comes from reading the VS Code extension. It isn't documented, and may change.
- Tasks run with the model and effort that your Claude Code and Codex settings use.
- When Claude refuses something in the middle and still finds another way, the task is under Needs you all the same.
- A command that a task leaves running on purpose, like a server, isn't stopped when the task is done.

## Checking it

`./build.sh` runs the tests first. They use stand-ins for `claude` and `codex` in `Tests`, so they need no login and no usage, and they cover the rules, reading the output, saving, git, the engine, a crash in the middle of a task, the command line and the keyboard.

```bash
dist/Lineup.app/Contents/MacOS/Lineup --render picture.png --state mixed
```

draws the panel with made-up tasks. The states are `empty`, `mixed`, `long`, `typing`, `waiting`, `problem`, `needsyou`, `cannot`, `folder`, `running`, `done` and `settings`.

| Variable | What it does |
|---|---|
| `LINEUP_HOME` | Another data folder. No notifications then |
| `LINEUP_CLAUDE`, `LINEUP_CODEX` | Another program instead of `claude` or `codex` |
| `LINEUP_CLAUDE_ARGS`, `LINEUP_CODEX_ARGS` | More arguments for them. Only with `LINEUP_HOME` |

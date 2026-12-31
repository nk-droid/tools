# Paperwork

**A Mac app for invoices and for keeping a portfolio, resumes, LinkedIn and GitHub in step.** It finds what you worked on from your Claude Code and Codex sessions, commits and calendar, and puts it on the next invoice with a click. When a new project belongs on your profile, Claude Code writes it up, and nothing changes until you approve it.

![Found work goes on an invoice, the PDF is saved, and a project is written up for the portfolio](docs/paperwork.gif)

<sub>Drawn with a made-up person, client and projects.</sub>

## Start it

```bash
./build.sh --install         # runs the tests, builds the app and puts it in /Applications
open -a Paperwork
```

It needs Apple's command line tools (`xcode-select --install`), and has only been tried on macOS 27. Two things are optional: Claude Code to write drafts, and `brew install tectonic` to build resumes from LaTeX.

The first time, press **Add old invoices** and choose PDFs of invoices you made before. Paperwork takes over your details, signature, numbers and row names from them. Then choose your work folders and profile folders in **Settings**.

When you close the window, a small icon stays in the menu bar. It shows how many things need you. Turn on **Open at login** in Settings, because reminders and the work log only work while the app is open.

## Invoices

| You want to | Do this |
|---|---|
| Start the next one | **New invoice**. The number goes up by one, and the work period starts at the last invoice |
| Choose the date | Click the date. Until you do, a draft has today's date |
| Add work | Press **Add** next to what was found, click a name from before, or **Add row** |
| Change a row | Type in it. Hours can be `4.5`, `4:30`, `4h 30m` or `45m` |
| Move or remove a row | Drag it by the lines on the left, or click the cross. **Undo** is at the bottom |
| Use last month's rows | **Copy rows from**, then fill in the hours |
| Send it | **Save PDF**, then **Show in Finder** |

Hours from sessions are marked **estimate** until you change them or click the mark. They are never rounded up to reach your usual hours.

## Profile

| Part | What it shows | What you can do |
|---|---|---|
| **Not public yet** | Changes that are only on this Mac | Publish them to GitHub, or copy the text for LinkedIn |
| **Doesn't agree** | A project that is missing somewhere, other dates for a job, or a PDF that is older than its source | Fix it, or say that's fine |
| **Waiting for your OK** | Drafts by Claude Code | Edit them, choose the places, see what changes, and approve |
| **What is where** | Every project and the places it is in | |
| **Not on your profile** | Repositories with real work in them | Write one up, or leave it out |

LinkedIn doesn't allow programs to change a profile, so its text is only copied for you to paste.

### Keys

| Key | What it does |
|---|---|
| Command + N | New invoice |
| Command + Return | Add a row |
| Command + S | Save the PDF |
| Command + 1, 2 | Invoices, Profile |
| Command + comma | Settings |

## In Topside

When an invoice is due, or a change isn't published yet, [Topside](../topside/README.md) shows one line about it. A click opens the right page here.

## Your data

- Everything is in `~/Library/Application Support/Paperwork`, readable only by you: your details with bank account and PAN, the signature, the invoices and the work log. None of it is in this repository.
- Paperwork makes no network requests of its own. Publishing goes through `git`, and `tectonic` may download LaTeX packages the first time. **Write it up** sends the README, the names of top folders and the commit titles of that one project to Claude, through the `claude` program on this Mac.
- Calendar access is off until you press **Connect**, and only the calendars you choose are read.
- Before a file of yours is changed, the old one is kept in the `backups` folder.
- **Publish** commits only the files Paperwork changed, and shows them before you agree.

## What it can't do yet

- Send an invoice by email, or know whether it was paid.
- See work that leaves no trace on this Mac, like calls that aren't in the calendar. Add a row for those.
- Read old invoices with another layout than the one it draws.
- Find jobs and prepare applications. That part is planned.

## More

[How it works, in detail](docs/details.md):
[how hours are found](docs/details.md#how-hours-are-found),
[the page](docs/details.md#the-page),
[old invoices](docs/details.md#old-invoices),
[the places of a profile](docs/details.md#the-places-of-a-profile),
[drafts](docs/details.md#drafts),
[approving and publishing](docs/details.md#approving-and-publishing),
[reminders](docs/details.md#reminders),
[the data folder](docs/details.md#the-data-folder),
[the command line](docs/details.md#the-command-line) and
[checking it](docs/details.md#checking-it).

Paperwork is one of my [tools](../README.md).

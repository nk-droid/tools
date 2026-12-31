# Paperwork in detail

What each part does exactly. For a quick look, see the [README](../README.md).

- [How hours are found](#how-hours-are-found)
- [The page](#the-page)
- [Old invoices](#old-invoices)
- [The places of a profile](#the-places-of-a-profile)
- [Drafts](#drafts)
- [Approving and publishing](#approving-and-publishing)
- [Reminders](#reminders)
- [The data folder](#the-data-folder)
- [The command line](#the-command-line)
- [Checking it](#checking-it)

## How hours are found

Paperwork reads when you asked something in Claude Code or Codex, and in which folder. All of it goes into one timeline:

- From one question to the next, the time counts for the folder you asked in. Someone with three sessions open is still one person, so **time is never counted twice**.
- A silence of more than 30 minutes is a break. Then 10 minutes count after the last question.
- What programs write into a session doesn't count: results of tools, notices about background tasks, summaries and agents.
- A day ends at 5 in the morning, so a late night belongs to the day before.
- On a day with commits but no session, the times of your commits are used in the same way. Commits by others never count.

Only projects inside your **work folders** are offered for an invoice. A project is the first folder below a work folder. Hours are given in half hours, for all days together. Meetings from the calendar count as long as they were.

Claude Code deletes its history after about a month. So Paperwork writes down each day in a log of its own, and a day in it never gets shorter.

Each row remembers which project and days it came from. What is on an invoice isn't found again, on this one or a later one. If you do more on the same day, only the rest is offered, and it goes into the same row. A project keeps the name you give its row. **Never suggest this** hides one, and Settings brings it back.

## The page

It has the form of the invoices it was made after: A4, with your details, who it goes to, the rows, the total, the bank details, the signature and the declaration. The letters are Open Sans, and Noto Sans for the ₹ sign. Both are free to use, and their license is next to them in `Resources/fonts`.

- Long names go on to a second line. With many rows, the rows first move closer together, and then the invoice gets a second page. The page with the total always has a row.
- An invoice can't be saved without rows, with a row that has no name or no hours, or with a number that exists already.
- Saving again replaces the PDF that Paperwork made for that invoice, and the old one goes to the Trash. A file with that name from anywhere else is left alone.
- When something on the page changes after saving, it says **Changed since the PDF**.

## Old invoices

They are read by where the words are on the page, so this works for PDFs with the same layout, not for scans. Every amount and the total are checked against hours and rate, and what doesn't add up is said.

With two versions of one number, the higher one is taken. Old invoices can be read and copied from, but not changed.

## The places of a profile

Each one is optional.

| Place | What Paperwork reads and changes |
|---|---|
| Portfolio | `src/data/projects.json` in the folder of the site, with a list called `items`. Dates of jobs come from `src/data/experience.json` |
| Resumes | Every `.tex` file in the folder that uses `\resumeProjectHeading` in a section called Projects, and the PDF next to it |
| LinkedIn texts | `05-projects.md`, with one `##` heading for each project. Dates of jobs come from `04-experience.md` |
| GitHub profile | `README.md`, with a list under a heading that has the word Projects in it |

Names count as the same when only capitals, spaces and dashes differ. A project that is hidden in a comment counts as hidden, not as missing.

**Not on your profile** lists repositories in your project folders that have at least 10 commits by you, one of them in the last 4 months, and aren't mentioned anywhere.

## Drafts

**Write it up** starts `claude -p` without any tools, so it can't open files or run anything. It gets the README, the kinds of files, the names of the top folders, the last 120 commit titles, and one entry from each place as an example of how you write. Names of files that usually hold secrets are left out.

- It is told to use only what is there, and to leave out people, customers and employers.
- Every number in the answer is looked up in what it was given. One that isn't there is pointed out.
- The link is off at first, because the repository may be private.
- You can edit everything before you approve it.

## Approving and publishing

**Approve** writes to files on this Mac only:

1. Every resume is built first. If one can't be built, or gets more pages than before, nothing is changed anywhere. Choose a project it replaces, which then stays in the file as a comment.
2. The old files are copied to `backups`.
3. All files are written, or none.
4. Copies of a resume's PDF in the site's `public` folder and in the LinkedIn `media` folder are replaced too, if they were the same as the old PDF.

**Undo** puts back every file as it was, unless one was changed since.

**Publish** is for a portfolio or GitHub profile that is a git repository. It shows the files and the commit message first. Then it checks that GitHub has nothing newer, builds the site if it can be built, commits only the files Paperwork changed, and pushes. Commits you made earlier and didn't push go out too, and it says how many.

## Reminders

| When | What happens |
|---|---|
| The invoice day in the month after the last invoice | One notification between 9 in the morning and 10 at night, a number in the menu bar, and a line in Topside |
| A change isn't published, or a text is ready to paste | The same |

Topside reads `needs.json` in the data folder. Each entry has a text, the page to open, and the first day it counts. `paperwork://invoices` and `paperwork://profile` open a page.

## The data folder

`~/Library/Application Support/Paperwork`. All files are readable only by you.

| File | What is in it |
|---|---|
| `details.json`, `signature.png` | What is on every invoice, your rate and your folders |
| `invoices.json` | The invoices and their rows |
| `work.json` | The work log |
| `names.json`, `hidden.json`, `calendars.json` | Names of projects, what is never suggested, and the chosen calendars |
| `profile.json` | Folders of the profile, drafts, and what isn't published yet |
| `needs.json` | What needs you, for Topside |
| `backups` | Files as they were before each change |

A file that can't be read is renamed and kept, never written over.

## The command line

The program is `/Applications/Paperwork.app/Contents/MacOS/Paperwork`.

| Command | What it does |
|---|---|
| `--import old1.pdf old2.pdf` | Takes over old invoices |
| `--pdf 16 file.pdf` | Writes invoice 16 to a file, without marking it as saved |
| `--login on` or `off` | Opens at login, or not |
| `--render file.png --tab profile --state draft` | A picture of the window with made-up data |

## Checking it

`./build.sh` runs all tests at the same time and stops if one fails. They use temporary folders, repositories and a remote on this disk, and made-up people. One part clicks and types in the real window, which is off the screen meanwhile. Resumes are only tested when `tectonic` is installed.

To see what Claude Code really writes about a repository, build the tests and run them with `claude <fonts folder> <repository> <portfolio folder>`. This uses some of your Claude usage.

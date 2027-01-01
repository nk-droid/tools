<img src="docs/icon.png" width="80" alt="">

# Paperwork

**A Mac app for the paperwork around work: finding jobs and applying, invoices, and a profile that stays in step.**

- **Jobs:** finds new ones every evening, and Claude Code prepares a resume, a letter and answers for the best. You check them, and only you press Submit.
- **Invoices:** finds what you worked on from your Claude Code and Codex sessions, commits and calendar, puts it on the next invoice with a click, tells you each evening what is new, and reminds you when one isn't paid.
- **Profile:** when a new project belongs on your portfolio, resumes, LinkedIn and GitHub, or one that is there has grown a lot, Claude Code writes the words. You see how each place will look, and nothing changes until you approve it.

![A note from Topside opens a prepared job. Its resume and letter are checked, and the form is filled in and sent. Then an invoice is made, sent and paid, a new project is written up, previewed and published, and the settings show what can be changed](docs/paperwork.gif)

<sub>The pictures on this page are drawn with a made-up person, client, companies and projects.</sub>

## Start it

```bash
./build.sh --install         # runs the tests, builds the app and puts it in /Applications
open -a Paperwork
```

It needs Apple's command line tools (`xcode-select --install`), and has only been tried on macOS 27. Two things are optional: Claude Code to read postings and write drafts, and `brew install tectonic` to build resumes from LaTeX.

The first time, press **Add old invoices** and choose PDFs of invoices you made before. Paperwork takes over your details, signature, numbers and row names from them. Then choose your work folders and profile folders in **Settings**.

When you close the window, a small icon stays in the menu bar. It shows how many things need you. Turn on **Open at login** in Settings, because the searches, reminders and the work log only work while the app is open.

## Jobs

The first time, open **Settings** from the Jobs page. Say what you want under **What you want**, fill in **On every application**, and switch on **Every day** under **Search**. Jobs needs the folder with your resumes, which you choose under Profile in Settings.

![A search finds new jobs. They are sorted and narrowed to the last 3 days and to tier 1, and one gets a star. It is prepared, its questions are answered, the letter is saved as a PDF and the form is filled in. Then come a follow-up, an interview, and a job added by hand](docs/jobs.gif)

| Step | What happens |
|---|---|
| **New** | The job pages of about 310 companies and a few public lists are searched twice every evening, at 6 and 10 unless you choose other times. Claude reads what is new, 12 at a time, and says why it fits and what the catch is |
| **Prepare** | Claude picks the resume to start from, puts the most useful lines and projects first, and writes the summary, a letter and answers. It may only use what your resumes say |
| **To apply** | Check the four parts. What only you can answer is on top. **Open the form** opens it in Chrome, where **Fill in this form** puts everything in. You press Submit |
| **Applied** | After 7 days without news you are reminded, with a short message to copy |
| **Interviews**, **Past** | Set a date and you're reminded the day before |

Above each list you choose how it is sorted: best first, newest, highest pay, fewest years asked, tier 1 first, remote first, fewest to answer, or by company. Good fits stay above the rest, and a star keeps a job on top. The plus button adds a job from a link or from its text.

**Posted** in the last 24 hours, 3 days, week or month: choose it above **New** and **To apply**. Each list keeps its own choice, and its last line says how many jobs are hidden.

**Tier 1** and **Tier 2** mark the companies that pay engineers in India best or have a strong name. A menu above the list shows only those. Right-click a job to give its company another tier. About 50 of these companies don't let programs read their jobs: they are links in Settings, under **Look yourself**.

When a post wants the cover letter as a file, press **Save as PDF** under **Letter**. This also works after you applied.

### Filling in forms

The Chrome helper works on Greenhouse, Ashby, Lever and Workable. To set it up once:

1. Switch on **Fill in forms** under **Chrome helper** in Settings.
2. Open `chrome://extensions` in the Chrome profile you apply from, and switch on **Developer mode**.
3. Press **Show the folder** under **Add it to Chrome**, and drag the folder **Chrome helper** onto that page.

It fills in a form only after you press **Fill in this form**. It keeps what you typed, and leaves questions about things like gender or disability, and boxes that agree to something, for you. It never presses Submit. For a form on another site, press its button in the toolbar of Chrome, and it fills in what it recognizes.

LinkedIn, Naukri, Cutshort, Instahyre, Wellfound and similar sites don't allow programs, so it doesn't work there. Copy the answers from Paperwork, and save the letter with **Save as PDF** if they want a file.

## Invoices

![The last invoice is late, so a reminder is copied, and then it is paid. Found work and a row by hand go on the next one. It is saved, synced in the evening, saved again, sent and paid. At the end a monthly reminder is set](docs/invoices.gif)

| You want to | Do this |
|---|---|
| Start the next one | **New invoice**. The number goes up by one, and the work period starts where the last invoice ended |
| Choose the date | Click the date. Until you do, a draft has today's date |
| Add work | Press **Add** next to what was found, click a name from before, or **Add row** |
| Change a row | Type in it. Hours can be `4.5`, `4:30`, `4h 30m` or `45m` |
| Move or remove a row | Drag it by the lines on the left, or click the cross. **Undo** is at the bottom |
| Use last month's rows | **Copy rows from**, then fill in the hours |
| Take in what you did since | **Sync**. It reads your sessions, commits and calendar again, and adds new hours to the rows they belong to. **+2 h** on a row adds only those |
| Send it | **Save PDF**, then **Show in Finder**. Press **I sent it** when it has gone out |
| Make one before its date | Choose the date and save it. On that day you're reminded to sync and send it |
| Change one you saved | Change anything, then **Save again**. **Undo changes** goes back to what is in the PDF |
| Change one you sent | The same. Then it waits to be sent again |
| Note that the money came | **It's paid**, on the invoice or in the list above another one. The day can be changed |
| Ask for the money | After 30 days, or as many as you choose in Settings, an invoice is marked as late. **Copy a reminder** gives you a few words to paste into a mail |
| Be reminded every month | A day and time next to **Last one not paid**, in the settings for invoices. You are told when the last invoice isn't paid by then |

Every evening at 8, or when you choose in Settings, it looks at your work by itself. You are told once when there are hours that aren't on the invoice yet.

Hours from sessions are marked **estimate** until you change them or click the mark. They are never rounded up to reach your usual hours.

## Profile

![A new project is written up and previewed on the resume and the LinkedIn text, approved and published. Another one gets an update, one that is missing on GitHub is added there, and then it is removed everywhere](docs/profile.gif)

| Part | What it shows | What you can do |
|---|---|---|
| **Not public yet** | Changes that are only on this Mac | Publish them to GitHub, or copy the text for LinkedIn |
| **Doesn't agree** | A project that is missing somewhere, other dates for a job, or a PDF that is older than its source | Fix it, or say that's fine |
| **Waiting for your OK** | Drafts by Claude Code | Edit them, choose the places, see what changes, and approve |
| **Changed since you wrote about it** | Projects that got a lot of new work since their text was written | Have an update written, or say that's fine until it has changed a lot again |
| **What is where** | Every project and the places it is in | Click the name of a place to see it, a check to remove the project there, or the cross to remove it from several places at once |
| **Not on your profile** | Repositories with real work in them | Write one up, or leave it out |

**Preview** shows your resumes as PDFs, and your LinkedIn texts and GitHub page the way others read them. With a draft open it shows the result before you approve it: what is new has a green line next to it, and **Before** and **After** switch between the two. [How it works](docs/details.md#preview).

Before a project is removed, you see every line that goes. **Remove and publish** changes the files on this Mac, makes the PDFs of your resumes again, and pushes your portfolio and GitHub profile. **Only on this Mac** leaves the publishing for later. The project's own repository stays as it is.

LinkedIn doesn't allow programs to change a profile. A new text is only copied for you to paste, and you're reminded to remove a project there yourself.

### Keys

| Key | What it does |
|---|---|
| Command + N | New invoice |
| Command + Return | Add a row |
| Command + R | Sync |
| Command + S | Save the PDF of the invoice, or of the letter that is open |
| Command + 1, 2, 3 | Jobs, Invoices, Profile |
| Command + comma | Settings |
| Esc | Back from a preview |

## In Topside

When there are new jobs or applications to check, a follow-up is due, an invoice has to be made or sent or isn't paid, a project has outgrown its text, or a change isn't published yet, [Topside](../topside/README.md) shows one line about it. A click opens the right page here.

The first time, a note also drops out of the notch: **Time to apply** after a search for jobs, or how many hours of new work there are for the invoice. Without Topside, you get a normal notification from macOS.

## Your data

- Everything is in `~/Library/Application Support/Paperwork`, readable only by you: your details with bank account and PAN, the signature, the invoices, the work log, and your applications with their answers. None of it is in this repository.
- The search for jobs asks public job boards, and tells them nothing about you. It is the only part that uses the network by itself, and it is off until you switch it on.
- Claude gets the words of your resumes and the posting. Your address, phone number, pay, notice period and other standard answers are never sent to it.
- Publishing goes through `git`, and `tectonic` may download LaTeX packages the first time. **Write it up** and **Write an update** send the README, the names of top folders and the commit titles of that one project to Claude, through the `claude` program on this Mac. An update also sends what is on your profile about it.
- Calendar access is off until you press **Connect**, and only the calendars you choose are read.
- Before a file of yours is changed, the old one is kept in the `backups` folder.
- **Publish** commits only the files Paperwork changed, and shows them before you agree.

## What it can't do yet

- Send an invoice by email, or see in your bank that it was paid. Press **I sent it** and **It's paid** yourself.
- See work that leaves no trace on this Mac, like calls that aren't in the calendar. Add a row for those.
- Read old invoices with another layout than the one it draws.
- See replies from companies. Move a job to Interviews or Past yourself.
- Fill in a form with several pages in one go. Press **Fill in the rest** on each page.
- Find every job. It looks for AI and software work in India or remote, because that is what I look for. Which companies and words it uses is in `Resources/jobs`.

## More

[How it works, in detail](docs/details.md):
[finding jobs](docs/details.md#finding-jobs),
[preparing an application](docs/details.md#preparing-an-application),
[the Chrome helper](docs/details.md#the-chrome-helper),
[how hours are found](docs/details.md#how-hours-are-found),
[the page](docs/details.md#the-page),
[sending](docs/details.md#sending),
[old invoices](docs/details.md#old-invoices),
[the places of a profile](docs/details.md#the-places-of-a-profile),
[drafts](docs/details.md#drafts),
[updates](docs/details.md#updates),
[approving and publishing](docs/details.md#approving-and-publishing),
[reminders](docs/details.md#reminders),
[the data folder](docs/details.md#the-data-folder),
[the command line](docs/details.md#the-command-line) and
[checking it](docs/details.md#checking-it).

Paperwork is one of my [tools](../README.md).

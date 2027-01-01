# Paperwork in detail

What each part does exactly. For a quick look, see the [README](../README.md).

- [Finding jobs](#finding-jobs)
- [Preparing an application](#preparing-an-application)
- [Answers](#answers)
- [The Chrome helper](#the-chrome-helper)
- [How hours are found](#how-hours-are-found)
- [The page](#the-page)
- [Sending](#sending)
- [The money](#the-money)
- [Old invoices](#old-invoices)
- [The places of a profile](#the-places-of-a-profile)
- [Preview](#preview)
- [Drafts](#drafts)
- [Updates](#updates)
- [Approving and publishing](#approving-and-publishing)
- [Removing a project](#removing-a-project)
- [Every evening](#every-evening)
- [Reminders](#reminders)
- [The data folder](#the-data-folder)
- [The command line](#the-command-line)
- [Checking it](#checking-it)

## Finding jobs

`finder.py` asks about 310 companies and a few public lists for their jobs. None of them is read against its rules for programs. It takes a few minutes, runs at the [two times you choose](#every-evening), and can be started with **Search now**.

| Where | What |
|---|---|
| Job boards | Greenhouse, Lever, Ashby, Workable, Rippling and Y Combinator |
| Sites of large companies | Amazon, Apple, Atlassian, D. E. Shaw, Google, Intuit, Palo Alto Networks, and those that use Workday, Eightfold or Oracle, such as Nvidia, Microsoft, Salesforce and Walmart |
| Public lists | Himalayas, Jobicy, We Work Remotely, Hasjob and the monthly "Who is hiring" thread on Hacker News. Adzuna too, when there is a free key in `jobs/keys.json` |

- It keeps engineering jobs in AI at any company, and in software at AI companies, that are in India or remote and open to it. Posts older than 45 days are left out, or 21 days for Bengaluru.
- The same job on two sites shows once. A job you have seen isn't new again.
- The newest week comes first, in it remote jobs before those in a city, and then better tiers. Bengaluru comes last.
- Large sites are searched for machine learning, AI engineer and LLM, and only the first pages are read.
- The 49 companies on Workday and 4 on Eightfold share a host, which only gets one question at a time, slowly. When it says no twice, it is left alone until the next search. So these companies take turns, and the one that waited longest goes first. When one hasn't answered for two days, the end of the list says so.
- A search ends after about 5 minutes. What wasn't read by then waits for the next one.
- **Sorting** works inside each group, and every list remembers its own. What a post doesn't say goes to the end: many give no pay, and some no years. Pay in other currencies is compared in rupees, by the most a job pays. **Applied** can be sorted by the next follow-up, and **Interviews** starts with the next one.
- What is prepared in the evening is always taken from **Best first**. **Let Claude read** takes the first ones as you sorted them.
- **Doesn't fit** holds those below your least pay, above your most years, or that Claude read and didn't find right. The rules only use what a post says, so one without a pay stays.
- A job you prepared is looked up each time. When it is gone, it says **Closed**.
- **Also search** in Settings looks for the board of a company, and adds it when it has a job you could do from India.

### When it was posted

- The menu above **New** and **To apply** shows jobs of any time, or those posted in the last 24 hours, 3 days, week or month. **Let Claude read** then takes only those. The searches in the evening ignore it.
- Most sites give a time, and then 24 hours are exact. A few give only the day (Workday, Workable, Amazon, Google, Apple and others): there it means today and yesterday.
- A few sites don't say when. Those jobs are hidden as soon as you choose a time, and the last line of the list counts them.
- It is the date on the post, not the day Paperwork found it. A job can be new here and three weeks old.

### Tiers

`Resources/jobs/tiers.csv` has about 275 companies that hire for AI and software work. There is no official list, so this one is a judgement:

| Tier | Companies |
|---|---|
| **Tier 1** | Those that pay engineers in India the most, going by Levels.fyi, and the best known engineering companies, AI labs and trading firms |
| **Tier 2** | Other strong product companies, India's large startups, and the engineering centres of banks, retailers and chip makers |

- A company that isn't on the list has no tag, which says nothing about it.
- Right-click a job, or click the tag on its page, to choose another tier or none. It counts for every job of that company, and is kept in `jobs/rules.json`.
- The menu above **New** and **To apply** shows all companies, tier 1 and 2, or only tier 1. **Let Claude read** then takes only those. The searches in the evening read and prepare the best of all companies.
- **Look yourself** in Settings has the companies on the list whose sites don't allow programs or refuse them. To add a job from there, use the plus button.

### Reading

**Reading** gives 12 postings at a time to Claude with your resume and wishes, and gets back a fit, a reason and a catch for each. After a search in the evening this happens by itself. Then the best good fits are prepared, up to the number a day in Settings, and only while fewer than 10 drafts wait for you.

## Preparing an application

Claude Code runs without any tools and answers in a fixed form, so whatever a posting says, it can't open files or do anything.

- The lines of your work, skills and projects stay word for word. They only change places, and projects may come from your other resumes. The headline and the summary are written new.
- The resume never gets more pages than the one it came from. If it would, the last project is left out.
- Every number and every well-known tool in the new text is looked up in your resumes. What isn't there is pointed out, until you change it or say it's fine.
- All of it is saved in `jobs/files`. Your own resumes are never changed.

You can edit the headline, summary and letter, and swap the projects. The PDF is built again when you stop typing.

**Save as PDF** under **Letter** makes a page with your name, your contact details from **On every application**, the greeting, the letter and your name again. It suggests a name like `Asha_Rao_Lumenfjord_Cover_Letter.pdf`, and starts in Downloads or where you saved the last one. The Chrome helper attaches the same page by itself when a form asks for a letter as a file.

## Answers

Questions are filled in from three places: your details, **Your answers** in Settings, and what Claude found in your resumes. Greenhouse, Lever and Workable show their questions in advance. Those on Ashby come in when you open the form.

Left for you, on purpose:

- anything about gender, age, disability, religion and the like, and every box that agrees to something
- permission to work in another country, or a question that doesn't say which
- a choice where none of the options is clearly your answer
- pay, dates and notice, unless they are in **Your answers** in Settings
- what your resumes don't say. A hint shows what they do say about it

**Use everywhere** adds an answer to **Your answers** in Settings.

## The Chrome helper

A small extension in `extension/`. Chrome starts Paperwork itself for each message, so no port is open, and Chrome only lets this one extension do that.

- It can only read pages of Greenhouse, Ashby, Lever and Workable, and other pages when you click its button.
- The panel opens when the page is a job in **To apply**. **Fill in this form** needs a real click, so a page can't press it.
- What you typed stays. The panel lists what is left, and a click on one goes there.
- Press **I sent it** in the panel after you submitted, or **I applied** in Paperwork. The job moves to **Applied**.
- After an update, press the round arrow at Paperwork on `chrome://extensions`.

After 5 applications in a day it suggests to stop, because sites notice when someone applies in bulk.

## How hours are found

Paperwork reads when you asked something in Claude Code or Codex, and in which folder. All of it goes into one timeline:

- From one question to the next, the time counts for the folder you asked in. Someone with three sessions open is still one person, so **time is never counted twice**.
- A silence of more than 30 minutes is a break. Then 10 minutes count after the last question.
- What programs write into a session doesn't count: results of tools, notices about background tasks, summaries and agents.
- A day ends at 5 in the morning, so a late night belongs to the day before.
- On a day with commits but no session, the times of your commits are used in the same way. Commits by others never count.

Only projects inside your **work folders** are offered for an invoice. A project is the first folder below a work folder. Hours are given in half hours, for all days together. Meetings from the calendar count as long as they were.

Claude Code deletes its history after about a month. So Paperwork writes down each day in a log of its own, and a day in it never gets shorter.

Each row remembers which project and days it came from. What is on an invoice isn't found again, on this one or a later one.

**Sync** works on drafts and on saved invoices, up to the last day of **Work from**, until you say that it was sent. An invoice can so be made early and brought up to date before it goes out.

- New hours go into the row of the same project or meeting, on top of what is there. That is also so when you typed the hours yourself.
- They are rounded together with the hours before them. Less than what makes half an hour waits, so syncing every day doesn't add up to more than you worked.
- Rows you typed without a project are never changed, and a new project waits under **Found** until you add it.
- Nothing on an invoice changes without a click, and **Undo** takes a sync back.

A project keeps the name you give its row. **Never suggest this** hides one, and Settings brings it back.

## The page

It has the form of the invoices it was made after: A4, with your details, who it goes to, the rows, the total, the bank details, the signature and the declaration. The letters are Open Sans, and Noto Sans for the ₹ sign. Both are free to use, and their license is next to them in `Resources/fonts`.

- Long names go on to a second line. With many rows, the rows first move closer together, and then the invoice gets a second page. The page with the total always has a row.
- An invoice can't be saved without rows, with a row that has no name or no hours, or with a number that exists already.
- Saving again replaces the PDF that Paperwork made for that invoice, and the old one goes to the Trash, also when the number has changed. A file with that name from anywhere else is left alone.
- When something on the page changes after saving, it says **Changed since the PDF**. **Undo changes** puts back the number, the date and the rows that are in it.

## Sending

Paperwork doesn't send anything. **I sent it** only writes down that you did, and it can be undone.

- Until then you are reminded: on the date of the invoice when you saved it before that date, or else the day after you saved it. Only the newest invoice is watched.
- A sent invoice takes no more work, so **Sync** and **Found** are gone from it. When it went out before its date, the next invoice starts on the day you sent it, and nothing in between is lost.
- You can still change it. Then it says **Changed since you sent it**, and after **Save again** it waits to be sent once more.
- When you have changes that aren't in the PDF, save them first.
- **Invoice 16 wasn't sent**, in the list of all invoices, takes it back later.

## The money

**It's paid** writes down that the money came. It takes the place of **I sent it**, and can be undone. Paperwork doesn't look at your bank.

- Invoices that were sent and aren't paid are listed above whichever other invoice is open, so you don't have to look for them.
- One is late 30 days after you sent it. The number of days is in Settings, under **Late after**. Then it turns orange, and you are reminded once.
- **Copy a reminder** puts a few polite words with the number, amount and day on the clipboard, for a mail to the client. After that you are reminded again in a week.
- For a reminder on the same day of every month, see [below](#a-reminder-every-month).
- When the money came earlier, choose the day next to **Paid on**.
- A paid invoice takes no more work. You can still correct it and save it again, and it stays paid.
- **Invoice 16 wasn't paid**, in the list of all invoices, takes it back later.
- Invoices that were made before Paperwork aren't followed, except the last one when you want a reminder every month.

### A reminder every month

Next to **Last one not paid**, in the settings for invoices, type a day of the month and choose a time, in steps of half an hour. When the last invoice isn't paid by then, you are told. An empty box turns it off.

- It is always about the last invoice that went out, whichever that is by then. When that one is paid, nothing comes.
- It comes at that time, also early in the morning or late at night. When the Mac was asleep, it comes when you are back.
- It doesn't count on the day an invoice is sent, or in the week after **Copy a reminder**.
- For the 29th to the 31st, a shorter month uses its last day.
- The reminder after 30 days stays as it is, and is the one for earlier invoices.
- The last invoice can be one from before Paperwork. With this on, it is in the list of unpaid ones too, so you can say it is paid.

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

## Preview

Open it with **Preview** next to **What is where**, with the name of a place there, or with the button at the top of a draft, a missing project or a removal.

| Place | What you see |
|---|---|
| Resume | The PDF next to the `.tex` file. With a change, a new PDF that is made in a temporary folder |
| LinkedIn | Every `.md` file in the folder, one tab each. Texts in a block have a button that copies them |
| GitHub | `README.md`, with its links, tables, badges and pictures |

- No file changes by looking. **Approve** is still the only thing that writes.
- While you type, a resume is made again after a short pause. A longer one says so, like **3 pages, it was 2**, because it [wouldn't be taken](#approving-and-publishing).
- The green line is for words that aren't there now. What goes away is only in the list of changes on the right.
- Nothing is loaded from the internet. Badges are drawn by Paperwork, and other pictures from the web are only named.
- A link to a picture, film, PDF or text opens. Any other file is only shown in the Finder.
- The portfolio has no preview, because it's a site and looks different on every screen. Its name opens the file.

## Drafts

**Write it up** starts `claude -p` without any tools, so it can't open files or run anything. It gets the README, the kinds of files, the names of the top folders, the last 120 commit titles, and one entry from each place as an example of how you write. Names of files that usually hold secrets are left out.

- It is told to use only what is there, and to leave out people, customers and employers.
- Every number in the answer is looked up in what it was given. One that isn't there is pointed out.
- The link is off at first, because the repository may be private.
- You can edit everything before you approve it.

## Updates

**Changed since you wrote about it** lists a project when all of this is true:

- Its words are at least a week old.
- You made at least 20 commits since, and a sixth of what there was before.
- At least 5 of them add something. That is read from their titles, like `added routes`. Tests and documents don't count.

How old the words are comes from the history of your portfolio and GitHub profile, for each project by itself, so a change to another one doesn't count. Only when neither has the project, the date of the file counts. The project's folder is found by its name or by the link next to it. When there are several copies, it's the one you worked on last.

**That's fine** hides it until all of this is true again. Topside tells you once about a project, and again only when the number of commits has doubled.

**Write an update** works like [Write it up](#drafts), with these differences:

- Claude gets what is on your profile now, and the commits since. It looks for what the project can do now that it couldn't before, and names those on top of the draft.
- The entry keeps its place, name, link and pictures. Only the words, the technologies, the skills and the date are new. When you worked on it after the date that is there, the later month is filled in.
- Each resume keeps its own angle, and as many points of about the same length. If one would still get another page, nothing is changed anywhere.
- On a resume, `**` around words makes them bold, and backticks make them look like code.
- What is hidden isn't chosen at first, and stays hidden when you choose it.

## Approving and publishing

**Approve** writes to files on this Mac only:

1. Every resume is built first. If one can't be built, or gets more pages than before, nothing is changed anywhere. Choose a project it replaces, which then stays in the file as a comment.
2. The old files are copied to `backups`.
3. All files are written, or none.
4. Copies of a resume's PDF in the site's `public` folder and in the LinkedIn `media` folder are replaced too, if they were the same as the old PDF.

**Undo** puts back every file as it was, unless one was changed since.

**Publish** is for a portfolio or GitHub profile that is a git repository. It shows the files and the commit message first. Then it checks that GitHub has nothing newer, builds the site if it can be built, commits only the files Paperwork changed, and pushes. Commits you made earlier and didn't push go out too, and it says how many.

## Removing a project

Click a check under **What is where** to remove a project from that place, or the cross at the end of its row for all of them. Then choose the places, and click a name to see what goes there. A hidden project can be removed in the same way.

1. With **Remove and publish**, GitHub is asked first. What is newer there is taken in, if that doesn't touch your own unfinished changes. If it can't be, or GitHub can't be reached, nothing is changed anywhere.
2. The entry is taken out of each file, and the rest stays word for word. In the LinkedIn text, the numbers after it move up by one.
3. Resumes are built again, and the copies of their PDFs are replaced as [above](#approving-and-publishing).
4. Each repository gets one commit, like `removed fernway`, and is pushed. If something else would go out with it, you see all of it and are asked first.

- The last project of a list can't be removed, because a resume can't be built without one and a site would have an empty part.
- **Still named in** lists other files that name the project, like a case study on the site or your Featured texts for LinkedIn. Paperwork doesn't change those.
- A project you removed on purpose isn't listed under **Doesn't agree**.
- **Undo** puts everything back, until it is published. The old files are always in `backups`.
- The repository of the project itself isn't touched, here or on GitHub.

## Every evening

| What | When | What you are told |
|---|---|---|
| Search for jobs | 6 PM and 10 PM | **Time to apply**, with how many applications are ready to check and how many new jobs fit you |
| Look at your work | 8 PM | How many hours aren't on the invoice yet, and for which projects. Also when a project has [outgrown its text](#updates) |

The times are in Settings, under **Jobs** and **Invoices**.

- The note about jobs comes when Claude has read what is new and prepared the best. You get none when nothing is new and you applied to something that day, or after 5 applications in a day.
- The note about work is for the invoice that wasn't sent yet, or else the next one. The same hours aren't told twice. Nothing goes on the invoice without a click.
- When the Mac was asleep or Paperwork was closed at that time, it catches up as soon as it can that night, until 5 in the morning. Two searches that were missed become one.
- When the search doesn't work, for example without internet, it tries again after 50 minutes.
- You get no note when the page is open in front of you.

## Reminders

| When | What happens |
|---|---|
| A search for jobs or the look at your work found something | One note after it, a number in the menu bar, and a line in Topside. Opening Jobs or Invoices is enough to clear it |
| A follow-up is due, or an interview is tomorrow | One note during the day, a number in the menu bar, and a line in Topside |
| A saved invoice has to be sent, or it is the invoice day in the month after the last one | The same |
| An invoice that was sent is late, and again a week after you asked | The same |
| The day and time of the month you chose, when the last invoice isn't paid | The same, but at that time |
| A change isn't published, a text is ready to paste, or a project still has to be removed on LinkedIn | The same |

The notes come from Topside, at the notch. When Topside isn't running, macOS shows them as notifications.

Topside reads `needs.json` in the data folder. Each entry has a text, the page to open, and the first day it counts. Some also have a title, more details, when a search ended, or the exact time to tell you. `paperwork://jobs`, `paperwork://invoices` and `paperwork://profile` open a page.

## The data folder

`~/Library/Application Support/Paperwork`. All files are readable only by you.

| File | What is in it |
|---|---|
| `details.json`, `signature.png` | What is on every invoice, your rate and your folders |
| `invoices.json` | The invoices and their rows |
| `work.json` | The work log |
| `evening.json` | When it last looked at your work in the evening, and what it told you |
| `names.json`, `hidden.json`, `calendars.json` | Names of projects, what is never suggested, and the chosen calendars |
| `profile.json` | Folders of the profile, drafts, what isn't published yet, and when you last said that the words about a project are fine |
| `jobs/inbox.json`, `jobs/seen.json` | The jobs that were found, and which were seen before |
| `jobs/tracks.json` | What became of each job, with the letter and answers |
| `jobs/about.json`, `jobs/rules.json` | Your details and standard answers for applications, and what to look for, with the tiers you changed |
| `jobs/sites.json` | When each Workday and Eightfold site answered last, so that they take turns |
| `jobs/companies.csv`, `jobs/keys.json` | Companies you added, and a key for Adzuna |
| `jobs/files` | The resumes and letters that were made |
| `Chrome helper` | The extension that Chrome loads |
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
| `--render file.png --tab profile --state draft` | A picture of the window with made-up data. In the settings, `-open Bank` opens that line. `--state seeresume`, `seelinkedin` and `seegithub` show a preview, which needs `--wait 3` for a resume |

The search also works without the app: `python3 Resources/jobs/finder.py some/folder run`. Its first lines say what else it does.

## Checking it

`./build.sh` runs all tests at the same time and stops if one fails. They use temporary folders, repositories and a remote on this disk, and made-up people. One part clicks and types in the real window, which is off the screen meanwhile. Resumes are only tested when `tectonic` is installed. The Chrome helper is tested in a real browser with copies of the four kinds of forms, when `node` and a Chromium from Playwright are there.

To see what Claude Code really writes about a repository, build the tests and run them with `claude <fonts folder> <repository> <portfolio folder>`. With `update <fonts folder> <profile.json>` they say which projects changed a lot, and with `write` after that, what Claude Code would change. Neither touches a file, but both use some of your Claude usage when something is written.

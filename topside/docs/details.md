# Topside in detail

What each part does exactly, where it gets its data, and what it can't do. For a quick look, see the [README](../README.md).

- [The pages](#the-pages)
- [Alerts](#alerts)
- [Answering from the notch](#answering-from-the-notch)
- [Snooze and remove](#snooze-and-remove)
- [Second opinion](#second-opinion)
- [States](#states)
- [What is left](#what-is-left) and [time left](#time-left)
- [Weekly use](#weekly-use)
- [Not pushed yet](#not-pushed-yet)
- [Tonight](#tonight)
- [Subscriptions](#subscriptions) and [the Google Cloud bill](#google-cloud-bill)
- [Cleanup](#cleanup)
- [CPU, GPU and memory](#cpu-gpu-and-memory)
- [Network speed](#network-speed)
- [Where the data comes from](#where-the-data-comes-from)
- [Known gaps](#known-gaps)
- [Checking it](#checking-it)

## The pages

The left of the notch picks the page. The right has the options for that page: which tool, which day, or which kind of subscription. Everything goes back to normal when the board closes.

When the board was opened with the pointer, typing still goes to the app in front. The first arrow key, or the shortcut, takes the keyboard for the board. Escape closes the board either way.

**Closed:** The number of sessions working (left) and needing you (right). If none need you, the right side shows a limit with less than 15% left, or else how many sessions just finished. With nothing going on, only the notch shows.

**Sessions**

- **Limits:** One tile for each tool, with how much of the 5-hour and weekly limit is left and when it is full again. The top right corner only says something when it matters: that the limit runs out before then, when a used up one is back, or how old the numbers are. With one tool, each limit has its own tile.
- **The list:** Sessions by state, one line each: the project, what it is about and what it is doing, the logo of the tool, and the time. A session that needs you has a second line, so its question fits. If there is a story before the question and no room for both, only the question shows. Point at a row to read all of it, and click it to go to its window. The logos are left out while every session is from the same tool. The names at the top right narrow the list down to one tool. They are there when more than one tool has a session or limits. For Antigravity, see [Antigravity](#antigravity).
- **Many sessions:** Idle ones stay folded into one line. When the rest doesn't fit, what is left goes first, then only two agents are listed for each session, then agents are only counted and every session has one line, and after that the list scrolls.
- **Answering:** When Claude asks for permission, the row shows the exact command or change with Allow and Deny. When it asks a question, the row shows the choices. A note drops out of the notch too. See [Answering from the notch](#answering-from-the-notch).
- **Snooze and Remove:** Point at a session that needs you to take it off the list, for a while or until it does something new. See [Snooze and remove](#snooze-and-remove).
- **What is left:** Under a session at work is what it still has to do and what waits for you, and **Pending** shows all of it, also for a session that stopped. See [What is left](#what-is-left).
- **Review:** Point at a session that stopped to have the other tool look at what it changed. See [Second opinion](#second-opinion).
- **Background work:** Agents, commands and monitors a session started are listed under it, with what each Claude and Antigravity agent is doing right now. A session that is only waiting for them counts as working, and is done when they are.

**Summary**

- **Today and Yesterday:** What each project finished today or yesterday, and everything that waits on you. Each project shows its latest result. Click it to see all of them. A day ends at 5 in the morning. Runs under a minute are left out unless a project has nothing else.
- **Not pushed yet:** Under Today, projects with commits that are only on this Mac. See [Not pushed yet](#not-pushed-yet).
- **Week:** Which projects used the weekly limit, for each tool. Click a project to see its sessions. Clicking the limits on the Sessions page goes there too.
- **Tonight:** What sessions left open that can be done while you sleep, and how last night went. See [Tonight](#tonight).

**System**

- **CPU, GPU and memory:** How busy this Mac is, with the last two minutes as a graph and the temperature of the chip. Click one for the six apps that use the most. See [CPU, GPU and memory](#cpu-gpu-and-memory).
- **Network:** How much is going down and up right now, for all apps together. Click the speed test for the most your connection can do. See [Network speed](#network-speed).
- **Disk:** Free space and the three biggest folders. Click the row to see more, and a folder to see it in Finder.
- **Cleanup:** Old project copies and build folders, with the space each would free. Point at a row to move it to the Trash, which needs a second click. See [Cleanup](#cleanup).
- **Servers:** Every program and container project that listens on a port, with how long it has run. Click a port to open it in the browser. A program with more than four shows the first three, and **11 more** opens the rest. Point at a row to stop it, which needs a second click. Shared ports and tunnels that open a port to the internet are marked. Databases installed on the Mac can't be stopped here.

**Subscriptions**

Free trials, paid plans and cancelled ones in one list, with the last safe day to cancel, the next renewal, the price, the card and account used, and the page to cancel on. The top shows the next charge and what everything costs a month. See [Subscriptions](#subscriptions).

## Alerts

- **A session is done:** when a session has worked for a minute or more and is done, a note drops out of the notch with the first line of its answer, or its question. Several at once are combined. Stopping a session by hand gives no alert.
- **A snooze is over:** once, when the time you chose is up. If the session was closed in the meantime, there is no note.
- **A review is ready:** what the other tool found, unless the board is open and shows it already.
- **Usage is back:** when a session stopped because a limit was used up and there is usage again, a note says so, once per stop. The row stays under Needs you for a day.
- **The disk is getting full:** once when less than 20 GB is free and once below 8 GB. The closed notch shows the free space too.
- **Claude asks something:** see [Answering from the notch](#answering-from-the-notch).
- **A trial or long plan is about to charge:** see [Subscriptions](#subscriptions).
- **Something can go on tonight**, and **the night is over:** see [Tonight](#tonight).
- **Google Cloud costs money:** see [Google Cloud bill](#google-cloud-bill). It goes with the alert for trials and plans in the gear menu.
- **Paperwork has something:** once for each thing. What its searches in the evening found comes right after them, or when you are back that night, until 5 in the morning. A reminder with a time you chose comes at that time. The rest comes from 9 in the morning, together. **Open** goes to the right page.

Alerts make no sound, show for 12 seconds (30 for prompts, subscriptions, Paperwork and Tonight), and wait until someone is at the Mac. The gear menu turns each kind off, except for a snooze, a review or the end of a night. An alert is skipped if the board is open at that moment.

## Answering from the notch

Choose Turn on on the Sessions page, or "Answer Claude's prompts here" in the gear menu. It adds one entry to `~/.claude/settings.json`, a hook for permission prompts, and changes nothing else in it. The file as it was is kept in `~/Library/Application Support/Topside`. Turning it off removes the entry. Sessions that are already open pick it up.

- The prompt also shows in Claude Code as usual. Whichever is answered first counts.
- If the board isn't running, Claude Code asks as it always does.
- A command that is too long to show in full, or has hidden characters, can't be allowed from the notch, only denied or opened.
- For the first 0.7 seconds after the board opens or a prompt arrives, answers are ignored, so a click or key meant for something else can't allow anything.
- **Replies and Continue aren't possible.** Claude Code marks text that comes in from outside as not written by the user, and Claude rightly doesn't treat it as a yes. Click the row to go to the window instead.
- Codex and Antigravity prompts can't be answered here.

## Snooze and remove

Both are on every session under Needs you, and under Waiting on you on the Summary page. They only change what Topside shows. Nothing is sent to Claude, Codex or Antigravity, and a prompt keeps waiting in its own window.

- **Remove** takes the session off the list until it does something new, such as asking another question. Closing it and opening it again isn't something new.
- **Snooze** hides it for 1 hour, 3 hours or until tomorrow at 9 in the morning. Late at night, before 5, that is the same morning. Then it is back for a day, with a note. If it does something new before that, it is back right away.
- Until then the session is with the idle ones, where a clock marks the snoozed ones. Point at it and click **Put back** to undo either.
- The closed notch doesn't count it, and it gives no alert that usage is back.
- A session that is already closed can be removed on the Summary page too, but it isn't on the Sessions page, so it can't be put back.

With the keyboard: S and then 1, 2 or 3 to snooze, R to remove, P to put back. Snoozes are remembered when Topside or the Mac restarts.

## Second opinion

**Review** is on every session that stopped. Codex reviews what Claude did, and Claude reviews what Codex and Antigravity did. The result shows under the session: no problems, or a line for each one. Point at a line to read when it goes wrong, and click it to open the file at that line in VS Code. **Copy and open** copies all of them with a short request to check and fix them, and opens the session, so you can paste it there.

- **What it reads:** the changes that aren't committed yet, in the project where the session edited the most. If its work is committed, it reads everything from the last day the session worked, which starts at 5 in the morning. Files the session edited come first, then the newest. Other changes from the same time are included too, because a session can also change files with commands.
- **What it leaves out:** files that usually hold passwords or keys, such as `.env`, `.pem` and credentials files, and files that a program wrote, such as lock files and pictures. Changes that are too long are only named, and the reviewer looks into the ones that matter. At most 40 files are looked at. It is told not to open files with passwords, and Claude is also blocked from opening the usual ones.
- **What it can do:** only read. Codex runs in its read-only sandbox without your Codex settings, so none of your connected tools are there. Claude gets only the tools for reading and searching files, and no hooks run.
- **What it costs:** part of the other tool's 5-hour limit, more for big changes. That is why it only runs when you ask. If the limit is used up, it says when it is back. It stops after 20 minutes.
- It reports only problems it is sure about, 8 at most, and can still be wrong. The copied text asks the session to check each one first.
- The result goes away when the session is back at work, when you close it, or when Topside restarts.

## States

| State | Meaning |
|---|---|
| Needs you | In the last day: asked a question, asked for permission or an answer (not for Codex), ran out of usage or stopped with an error |
| Working | Running now, or waiting for agents, commands or monitors it started |
| Just finished | Stopped within the last hour |
| Idle | Everything else |

## What is left

A small model reads the end of the session's log and says three things: what is still to do, what only you can do or decide, and how many more minutes it takes. Nothing in the sessions themselves is interrupted.

| Session | When it is read |
|---|---|
| Claude, at work for more than 2 and a half minutes | By itself while the board is open, and again every 5 minutes. Three at a time |
| Claude or Codex, at work or stopped | When you press **Pending**, or E. **Check again** or E reads it once more |

- **What you see:** one line with what is left, and an orange one with what waits for you. Click them for the whole list. X goes back to one line. Under a session that stopped, it stays until you close it or the session goes on.
- **What is read:** your last 4 messages, the last replies, what was said in this run, what its last 40 steps were for, and what runs in the background. Commands, what they printed, and files are left out.
- **Who reads it:** the tool the session runs in. For Claude that is Haiku, without any tools, hooks or connected servers. Codex runs in its read-only sandbox without your settings.
- **What it costs:** a check takes 6 to 10 seconds and a very small part of the 5-hour limit. It isn't done by itself when less than 6% of a limit is left. Codex uses more, about 13,000 tokens, so it only runs when you ask.
- It can be wrong or miss something, because it only knows what the log says. The session itself knows best.
- **Check what is left by itself**, in the gear menu, turns off the first row of the table.

It isn't there for Antigravity sessions.

## Antigravity

Conversations of the Antigravity app, its editor (Antigravity IDE) and its command-line tool `agy` are on the board together, like sessions of the other tools.

- **Which ones show:** those that did something in the last day, while Antigravity runs, also in the background. It doesn't say which conversations are open, so they can't go away when you close them. Agents are listed under the conversation that started them.
- **Click** brings the app to the front, or opens the project's folder in the editor. Antigravity has no link to one conversation.
- **Limits:** Gemini models have a 5-hour and a weekly limit, and Claude and GPT models in Antigravity have two of their own. The second pair shows once any of it is used: as one line with the limit that has less left, or as tiles of its own when only Antigravity is shown. A session that ran out is checked against the pair its model uses. **Week** counts only Gemini models.
- **Not there:** answering prompts, **Pending** and **Tonight**.
- **Updates:** asking for the limits would also make `agy` look for a newer version of itself and install it. Topside turns that off for its own question.

## Time left

When the log was read, the range comes from there and counts down. When that time is over, it says "longer than usual" and reads the log again.

Measured at 128 random moments in real Claude runs of 5 minutes to 2 hours, it was right 9 times in 10, with a range of about half an hour. The way below was right as often, but its range was about 50 minutes, and 1 time in 6 it had no answer.

Otherwise it comes from that session's own past runs that lasted longer than the current one, or from the tool's other open sessions when it has fewer than 12. It covers the middle 70% of them. "Longer than usual" means fewer than 4 past runs lasted this long.

## Weekly use

Each request in the tools' own files is weighed by its tokens and the model's price, and the used part of the weekly limit is split by those weights. It is an estimate: the tools don't publish how they count. Use on other computers or on claude.ai isn't in those files, so it is spread over the projects shown.

## Not pushed yet

Topside looks for git projects in the folders under your home folder that hold projects with an open session, 5 levels deep. The list of projects is made again after 10 minutes, and their state is read while the page is open.

- **What counts:** commits on the branch that is checked out and that aren't on the server as of the last fetch or push. Commits on other branches aren't listed. Topside doesn't fetch by itself.
- **The list:** up to five projects with a commit in the last 30 days. The rest is behind one line. A row shows the last commit, or what was found, and the branch if it isn't `main` or `master`. Click it to see what was found, the commits, and how many files aren't committed.
- **Only on this Mac:** the project has no server to push to.
- **GitHub has 3 newer:** pull those first. There is no button for it, because the two may not fit together.

**The check** goes through everything the commits add, one commit at a time, so a key that was taken out again later is still found. It stops at:

- private keys, and tokens of AWS, GitHub, GitLab, AI services, Google, Slack, Stripe, SendGrid, npm, Hugging Face and Telegram
- a database address with a password in it, unless the database is on this Mac
- files that usually hold passwords or keys, such as `.env`
- files over 100 MB, which GitHub refuses
- your phone number, PAN, bank account number and address, if they are filled in in [Paperwork](../../paperwork/README.md)

These only get a line in the open row: something that looks like a password, a Google API key (fine in a website for Firebase), files over 50 MB, middle dots between words, and an AI tool named as author.

Topside says what it found and where, never the key itself. Nothing of this leaves the Mac. It knows these kinds only, so finding nothing isn't proof that there is nothing.

**The push** sends the newest commit that was checked, to the branch with the same name. Commits made after the check stay for the next time. It never forces, and a check of the project's own before a push still runs. git uses the login it already has, and can't ask for a password here. For a new branch, it is set to follow the one on the server afterwards.

## Tonight

**What is listed:** sessions that stopped within the last day, also closed ones, without those you removed or snoozed. For each, a small model of the session's own tool reads the end of its log, the same part as for [What is left](#what-is-left), and sorts what is open into two kinds: what can be done without you, and what is for you. Pushing, publishing, deploying, sending, deleting for good, spending, logging in, anything on a server, and real choices are for you. Nothing is ticked at first. Passing over the page uses nothing: reading starts after a second.

**Start** makes one task in [Lineup](../../lineup/README.md) out of each session with something ticked. The task has what you ticked, the end of the log, and these rules: change files only in that project, take the way you would recommend and write it down, run the tests, commit only where that is usual and only on this Mac, and end with what is done, what isn't and what is for you. It runs in the project's folder, which is where the session changed files, or else where it was started.

- Claude works in auto mode, where its own check looks at each command. On top, `git push`, `gh` and publishing to npm are blocked. Codex stays in its sandbox, without network.
- Lineup runs them one after the other, also when its list is paused, and waits for a limit that is used up. See [Tasks for the night](../../lineup/docs/details.md#tasks-for-the-night).
- If Lineup isn't open, Topside opens it. It only shows in the menu bar.
- The Mac stays awake while tasks are left. Closing the lid still puts it to sleep.

**The notes:** once an evening Topside asks whether something should go on, at 3 AM unless you chose another hour or **Never** in the gear menu. It does so only if someone is at the Mac, and up to three hours later. For that it reads the sessions once. When everything has ended, or at 8 in the morning, another note says how it went. The results stay on the page until 8 in the evening. To stop, answer or open a task, go to Lineup.

## Subscriptions

One list for everything that charges a card or UPI, or will. An entry is one of these:

- **Trial:** listed under Decide soon in its last seven days, and under Free trials before that. "Keep it" moves it to Paid plans, with its price and card, and it renews from the day the trial ended. One that never charges moves to Free plans.
- **Paid:** paid for now, sorted by the next renewal. The next date is worked out from any earlier one, so it never needs updating.
- **Free:** an app you use on its free plan. Nothing is charged, so there is no date, price or alert.
- **Cancelled:** folded at the bottom, with Undo.

Each row has the logo, the plan and the projects that use it, the price, and when something happens next. A date has a year when it is more than a year away. Something that needs attention, like a missing date, takes the place of the plan. Click it for the rest: a bar that shows how much of the paid period has passed, what it adds up to in a year (or in a month, for a yearly plan), the account, the card or UPI, and the projects.

The logos of about 100 well-known services come with the app, in `logos.json`, so no website is asked about what is in your list. Others show their first letter. To add one, copy its shape and colour from [Simple Icons](https://simpleicons.org), where these are from. The logos belong to their owners.

### Adding one

Click Add and type it right on the board. An empty list shows the form by itself. Only the name is needed.

- For a trial, click how long it lasts, from 7 days to a year, or type the end date: `12 Jan`, `12/1`, `2027-01-12` or `14 days`. The form shows what it understood. A paid plan can start from any earlier renewal.
- Prices are in INR or USD, every week, month, 3 months, 6 months or year. Another currency works when typed with the price, like `9 EUR`, and so do words like `pay as you go`.
- It can be paid by card or UPI. A new entry starts with the currency and way to pay of the last one.
- A full card number is cut down to its last 4 digits when it is saved.
- Return goes to the next thing that is asked and then saves. Tab moves between fields. Escape goes back without saving.
- The board stays open while you type. A click outside closes it and keeps what you typed for when you come back.

To change or remove an entry, open its row and click Edit.

### Categories and projects

An entry can be Tech, Entertainment, Productivity, Learning, Health or Other. Well-known apps get theirs from the name, so Netflix is Entertainment and GitHub is Tech. Click another one in the form to change it. An app Topside doesn't know has none until you choose.

Tech entries also have **Projects**, for what uses the app or tool. Type the names with commas between them, or click a suggestion: projects already in the list come first, then ones with an open session. A name you started typing can be finished with a click. The projects show in the row. Changing the category to something else removes them when you save.

### Filters

All, Trials, Paid and Free, next to Add. Only the kinds you have are there. Cancelled ones are under All.

The row below narrows that down to one category, so Paid and Entertainment shows only the entertainment you pay for. It has the categories inside the filter that is on, and isn't there when they are all the same. Entries without a category are under Everything. The numbers at the top are for what is shown.

### The file

The list is kept in `~/Library/Application Support/Topside/subscriptions.json`. You never need to open it, but Claude or a script can change it too, and the board picks that up within a few seconds.

| Field | Meaning |
|---|---|
| `name`, `plan` | What it is. Only the name is required |
| `status` | `trial`, `active` or `cancelled`. The buttons on the page set this. If left out, an entry with `trialEnds` is a trial and any other is active |
| `trialEnds` | The day a trial charges, as `2027-01-31` |
| `cancelBy` | The last safe day to cancel a trial. The day before `trialEnds` if left out |
| `renews` | Any renewal date of an active plan, past or future |
| `price`, `currency`, `every` | For example `10`, `USD`, `month`. `every` can be `week`, `month`, `3 months`, `6 months` or `year` |
| `after` | Instead of a price, for example `pay as you go` |
| `charges` | `false` if a trial just stops, or if an active one is free |
| `card` or `upi` | What pays for it: `Visa ending 1234` or a UPI ID |
| `category` | `tech`, `entertainment`, `productivity`, `learning`, `health` or `other`. Worked out from the name if left out |
| `projects` | What uses it, for tech: `["website", "mobile"]` |
| `account`, `cancel`, `note` | Shown when the row is opened. `cancel` is the web address of the cancel or billing page. Never put a full card number here |

### When it warns you

- **Trial alerts** come a week, three days and one day before the last safe day, on that day, and once if the trial ends and nothing was chosen. On the last day, and until something is chosen, the closed notch shows a card too.
- **Renewal alerts** come a week and a day before a plan renews that charges every 3 months or less often. Weekly and monthly plans give none.
- Alerts only come while the app is running, so turn on Open at login.
### Good to know

- "I cancelled it" only notes that you did. The board never cancels anything itself and can't see your accounts.
- A trial without an end date is listed under Decide soon but gives no alerts.
- Monthly totals spread longer and weekly prices, leave out prices without `every`, and don't convert currencies.
- If the file has a mistake in it, the page says so and nothing is written to it.

## Google Cloud bill

An entry named Google Cloud or GCP can show what was really spent. Open it and click **Show spending**. The row then says how much of a trial credit is used, or what there is to pay this month, and the details show which projects used it.

Google has no way to look this up except an export of the bill to BigQuery, which has to be turned on by hand, once:

1. On Google's [billing export page](https://console.cloud.google.com/billing/export), under Standard usage cost, choose Edit settings.
2. Pick a project, create a dataset in the US or EU multi-region, and save. In those two, Google also adds this month and the one before.
3. Click Check again after a few hours. Older days can take up to five days to arrive.

- **The credit** is the first amount in the entry's name, plan or note, such as Google Cloud ($300). Without one, the row shows what was used this month.
- **Alerts** come at 50, 80 and 95% of the credit, and at the first real charge of a month.
- **It is never live.** Google adds to the export a few times a day and promises no schedule, so a sudden cost shows up hours later. For a hard stop, set a quota or a budget at Google.
- Topside looks every 6 hours, and every hour while the page is open. It needs `gcloud` and `bq`, signed in. The questions it asks are tiny, and BigQuery's free monthly amount is far more than that.
- A month starts at midnight in California, like Google's invoices.

## Cleanup

The System page looks every 12 hours at most, in the folders under your home folder that hold projects with an open session.

- **Project copies** are extra working copies made with `git worktree`. One is offered only if it hasn't been used for 3 days, has no uncommitted changes, all its commits are on a branch, and any files git ignores are the same in the main copy. A copy that is locked or in use is left alone.
- **Build folders** are ones a tool makes again, such as `node_modules`, `.venv` and `.next`. One is offered only if the file it is made from is beside it, git doesn't track it, and its project has been quiet for 14 days. Without git, a folder named frontend, backend or similar counts as part of the folder above it.
- The search goes 8 levels deep and takes the first 100 folders of any one folder, so projects below that aren't found. It takes a minute or two at low priority.
- The eight biggest are listed. Click the line below them for the rest.
- Everything is checked again right before it moves. Put back is there for a day, as long as the Trash isn't emptied.
- The size is what would really be freed. Package tools share files between copies, so it is often far less than Finder shows. The space comes back when the Trash is emptied.
- After emptying the Trash, `git worktree prune` in the main project clears git's record of the removed copies. Until then their branches can't be checked out elsewhere.

## CPU, GPU and memory

Each number is for the whole Mac: 100% is every core at work. So the apps add up to the number on the tile, while Activity Monitor counts 100% for each core.

- **Apps:** All processes of an app count together. Helpers of macOS count for the app they work for, and virtual machines show as **Containers**. Programs started in a project show its name. **macOS** is the system itself and programs that came and went between two looks, such as compilers.
- **Memory:** The tile counts what is in use, like Activity Monitor. An app also counts for what macOS compressed or moved to the disk, so the apps can add up to more than the Mac has.
- **Colours:** CPU and GPU turn orange after half a minute at 90% or more, or when the Mac slows down because it is hot. Memory turns orange when macOS says it is tight, and red when it is nearly full.

Nothing can be stopped from here. **Activity Monitor** opens the app that can. The numbers come from macOS and need no password. Every two seconds Topside reads the counters, which takes about a thousandth of a second. The temperature and the apps are only read while they are on the screen.

## Network speed

Download and Upload are measured every 2 seconds from the counters macOS keeps for Wi-Fi, Ethernet and phones on a cable. Traffic inside your own network counts too. What goes through a VPN is counted once.

The speed test is the one that comes with macOS (`networkQuality`). It takes about 15 seconds, talks to Apple's servers and runs only when you click it or press T. It moves as much data as the connection allows: about 360 MB at 100 Mbps, and more on a faster one. The last result stays until the next test.

Both are in megabits a second (Mbps), like internet plans. Divide by 8 for megabytes.

## Where the data comes from

| | Claude Code | Codex | Antigravity |
|---|---|---|---|
| Open sessions | `~/.claude/sessions` | Lock files held by running Codex programs | `conversations` in `~/.gemini/antigravity`, `antigravity-ide` and `antigravity-cli` |
| Activity and past runs | `~/.claude/projects` | `~/.codex/sessions` | The same databases |
| Permission prompts, errors | `~/.claude/session-manager` log | Session file (errors only) | The same databases |
| Prompts to answer | A hook, if turned on | Not available | Not available |
| Weekly use | `~/.claude/projects` | `~/.codex/sessions` | The same databases |
| Subscriptions | The list described above | The same list | The same list |
| The line about Paperwork | `needs.json`, which [Paperwork](../../paperwork/docs/details.md#reminders) writes | The same file | The same file |
| Limits | Saved copy in `~/.claude.json` | Session files and Codex itself | `agy usage` |
| What a session changed | `~/.claude/projects` and git | `~/.codex/sessions` and git | The same databases and git |
| Tasks of the night | The tasks in `~/Library/Application Support/Lineup` | The same | Not available |

Limits go out of date, so the app asks each tool for current ones: once at the start, every 2 minutes while the board is open, and every 10 minutes while that tool is working or has a session waiting for usage. In that case it also asks right after a reset. This runs a short `claude`, `codex` or `agy` process that calls no model and starts no session. If it fails, the board shows how old the numbers are.

"May run out in" assumes the rest of the window goes like the part so far. It shows only when that would be before the reset.

The app makes no network requests, except for the speed test and the pushes you start yourself, and never sees a login. The tools use their own. A review goes through `claude` or `codex`, and the Google Cloud bill through `gcloud` and `bq`.

## Known gaps

- The usage alert covers only sessions that are still open.
- Codex doesn't write approval prompts to its session files, so a Codex session waiting for approval shows as working.
- The Summary takes Claude's runs from the records its stop hook writes, so it needs at least one stop hook, such as the session manager's. A session that waits on you without ending in a question mark isn't listed under Waiting on you.
- Folder sizes are measured when the System page opens and are older than 12 hours. That takes a few minutes at low priority. Caches are npm, uv, pip, pnpm, Gradle, Homebrew, Playwright, CocoaPods and Xcode builds.
- The chip's temperature and the time each app spends on the GPU have no official source. If a macOS update takes them away, the temperature is left out, and the GPU shows only its total.
- Memory of programs that belong to another user or the system is counted without the compressed part.
- Commands older than 3 hours are treated as servers and left out, and so are monitors that never give up.
- What is left was only measured for Claude sessions. When Codex runs commands through scripts, its log doesn't say what they were for, so there is less to go by.
- What could go on tonight is the opinion of a small model, so read a line before you tick it.
- A review needs git. It can include changes that another session made in the same project on the same day.
- All of this relies on the tools' own files, which may change in an update.
- Antigravity was only tried on conversations that were over and on made-up ones. What a running one looks like comes from the format of its files.
- When nothing in its file changed for half an hour, or Antigravity was restarted, a conversation that was at work counts as stopped.

## Checking it

### What the board would show

`Topside --dump` prints what the board would show. Add `--ask` for current limits, `--week` for weekly use, `--cleanup` for what cleanup would offer, `--load` for CPU, GPU and memory with their apps, `--changes` for what a review of each session would read, `--push` for commits that aren't pushed and what the check finds in them, or `--bill` to look for the Google Cloud export. None of them change anything. `--push --dry` with the name of a project also asks the server whether a push would work, without sending anything. `--night` lists what could go on tonight, which asks the small model about each session, and starts nothing. `--review` with the start of a session's id asks for a real review, which uses some of the other tool's limit. `--pending` with one asks what is left there, and `--text` only shows what would be sent.

### Pictures

`Topside --render file.png` draws the board with made-up sessions. Pick the page and add what you want to see:

| Page | Options |
|---|---|
| Sessions | `--pending` with `--opened`, `--prompts`, `--several`, `--long`, `--offer`, `--codex`, `--antigravity`, `--other` for the limits of its other models, `--idle`, `--away` with `--times` or `--back`, `--review` with `--picked`, `--fresh` for limits that were just reset, `--alone` for sessions of Claude only, `--crowded` for many sessions with long names and questions, `--small` for the closed notch |
| `--today`, `--week` | `--more` opens a project |
| `--push`, commits on the Summary page | `--more`, `--asks` |
| `--night`, Tonight | `--none`, `--running` with `--started`, `--over` with `--more`, `--battery`, `--problem`, `--missing`, `--empty`, `--only` |
| `--mac`, the System page | `--load` with `cpu`, `gpu`, `memory`, `busy`, `tight` or `first`, `--room 2000` for a page that is too long, `--testing`, `--untested`, `--cleanup`, `--many` for a long list, `--moved`, `--more` |
| `--subscriptions` | `--trials`, `--paid`, `--free`, `--tech`, `--entertainment`, `--more`, `--login`, `--empty`, `--cloud` with `--most`, `--over`, `--ask` or `--off`, `--list file.json` for another list, `--opened` with the start of a name |
| `--subscriptions --form` | `--paid`, `--upi`, `--free`, `--projects`, `--edit`, `--wrong` |

`--notice` draws a note instead, `--notice --paper` one from Paperwork (`--work` for hours), and `--notice --night` one about tonight (`--over` for the morning). `--room 1400` helps if the picture is cut off, and `--plain` leaves out the gray around it.

### The running app

`--open-at-login on` or `off` does the same as the gear menu, and `status` says which it is.

`--pin` keeps the board open, `--sample 14` fills it with that many made-up sessions, and `--sample 14 --selftest` checks the shortcut and keys. The self-test takes the keyboard for a few seconds and waits for a pause in typing first.

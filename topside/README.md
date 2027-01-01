<img src="docs/icon.png" width="80" alt="">

# Topside

**A small Mac app in the notch for the things worth a quick look.** Point at the notch to see your Claude Code, Codex and Antigravity sessions, what got done, what this Mac is running, and what your subscriptions cost.

![A tour of the four pages: sessions, the apps that use the CPU and memory, a speed test and a cleanup, subscriptions with the Google Cloud credit and a new trial, the week, and a push. Then three tasks go on overnight, and the notch says in the morning how they went](docs/topside.gif)

<sub>Drawn with made-up sessions and subscriptions.</sub>

## The four pages

| Page | What you see | What you can do |
|---|---|---|
| **Sessions** | Every open session, its current step, about how long it still takes, what is left to do and what waits for you, and how much of each limit is left | Go to its window, answer Claude's prompts, ask what is pending, get a second opinion from the other tool, snooze or remove what can wait |
| **Summary** | What each project finished, commits that aren't pushed yet, which projects used the weekly limit, and what could be done tonight | Push after a check for keys and passwords, and hand open work to [Lineup](../lineup/README.md) for the night |
| **System** | CPU, GPU, memory, network speed, disk space, old files and running servers | See which apps use the most, test the speed, free up space, open or stop a server |
| **Subscriptions** | Trials, paid plans and free plans by category, what charges next, which projects use each tool, and what Google Cloud really cost | Add one, open its cancel page, note that you cancelled |

## Start it

```bash
./build.sh                   # runs the tests, then builds the app
open dist/Topside.app
```

It needs Apple's command line tools (`xcode-select --install`), and has only been tried on macOS 27.

**Open at login**, the alerts and **Quit** are in the gear menu. Alerts only come while Topside is running, so Open at login is worth turning on.

## Use it

![A command is allowed from the notch and a note says that a session is done. On the board a question is answered, what is left is opened, Codex reviews what Claude changed, a session is snoozed, and the list shows only Codex and then only Antigravity](docs/sessions.gif)

**Closed**, the notch shows how many sessions are working on the left. On the right it shows the most pressing thing: a trial to cancel today, sessions that need you, a limit or disk that is nearly used up, or what just finished. With nothing going on, only the notch shows.

**Open** it by pointing at the notch or with the shortcut. Pages are on the left of the notch, and the options for that page are on the right.

| Color | Meaning |
|---|---|
| Green | Fine, done or free |
| Orange or red | Wants your attention |
| Blue | Can be clicked, or is working |
| Gray | Everything else |

### Keys

**Control + Option + S** opens and closes it from any app.

| Key | What it does |
|---|---|
| Left, right | Change the page |
| Tab | Change the option on the right |
| Up, down | Pick a row |
| Return | Open it, or tick it for tonight. On Stop and Move to Trash, press it twice |
| A, D | Allow or deny the picked prompt |
| 1 to 9 | Choose an answer |
| S, R | Snooze or remove the picked session that needs you |
| P | Put it back, from the idle ones. On commits that aren't pushed: push them, pressed twice |
| E | Show what is left in the picked session, and what waits for you. Again to check once more |
| V | Have the other tool review what the picked session changed |
| C, X | Copy the problems it found and open the session, or close what is open under it |
| N | Add a subscription, on that page |
| C | Change the category, on that page |
| T | Test the network speed, on the System page |
| Escape | Close |

If you opened it with the pointer, typing still goes to the app in front until you press an arrow key or the shortcut.

### Not pushed yet

The Summary lists the projects whose commits are only on this Mac. Every one of those commits is looked through first, here on this Mac, for keys, passwords, private files and your own phone number, PAN, bank account and address (from Paperwork). If something is found, the row says what and where, and asks you to look before it offers **Push anyway**. A push sends exactly the commits that were checked, and never overwrites newer ones on GitHub.

### Tonight

**Tonight**, the last option on the Summary page, lists what each session left open that can be done without you, and what has to wait for you. Tick what should go on and press **Start**. Lineup then does it one task after the other while you sleep. Nothing is pushed, published or sent. In the morning a note says how it went, and the page has the results.

It needs Lineup to be built once, the lid open, and better a charger too.

### Paperwork

When [Paperwork](../paperwork/README.md) is waiting for something, like new jobs or an invoice that is due, the Sessions page has one line about it above the list. Click it, or press up from the first session and then Return, to open the right page in Paperwork. Without Paperwork, nothing shows.

### Alerts

A note drops out of the notch, without a sound, when:

| Alert | When |
|---|---|
| **A session is done** | It worked for a minute or more, and you didn't stop it yourself |
| **Claude asks something** | It wants permission or an answer, if answering from the notch is on |
| **A snooze is over** | The time you chose for a session is up |
| **A review is ready** | The other tool finished reading, and the board is closed |
| **Usage is back** | A session stopped because a limit was used up, and there is usage again |
| **The disk is getting full** | Less than 20 GB is free, and again below 8 GB |
| **Something is about to charge** | A trial is ending, or a plan of 3 months or longer renews |
| **Paperwork has something** | A search for jobs or work in the evening found something, or an invoice or follow-up is due |
| **Something can go on tonight** | Once an evening, at 3 AM or the hour you chose, if sessions left something that can be done without you |
| **The night is over** | Everything you started for the night has ended, or it is 8 in the morning |
| **Google Cloud costs money** | Half, 80% or 95% of a trial credit is used, or a month has its first real charge |

Alerts wait until someone is at the Mac. Each kind can be turned off in the gear menu, except for what you asked for yourself: a snooze, a review or a night.

## Your data

- Topside reads the files Claude Code, Codex and Antigravity already keep on this Mac, and never sees a login.
- It makes no network requests of its own, except for the speed test and the pushes you start yourself. For current limits it asks the `claude`, `codex` and `agy` programs, which use their own login.
- To say what is left, it sends the end of a session's log to the tool that session runs in, so to a company that has seen it already (not for Antigravity): your messages, what was said, and what each step was for. Never commands, what they printed, or files. For Claude sessions at work it does this by itself while the board is open. **Check what is left by itself** in the gear menu turns that off.
- For **Tonight** it sends the same, once for each session that stopped within a day: when you open that page, and once in the evening for the note. Choose **Never** under **Ask what goes on at night** in the gear menu to turn the evening one off.
- A review you ask for sends that session's changes to the other tool, so to OpenAI or Anthropic. Claude reviews what Antigravity did. Files that usually hold passwords or keys are left out of what is sent.
- The Google Cloud bill is read with Google's own `gcloud` and `bq` programs, only after you click Show spending.
- Your subscriptions are in `~/Library/Application Support/Topside/subscriptions.json`. Card numbers are cut down to their last 4 digits.
- Nothing is stopped, moved, pushed, started or allowed without a click or a key press.

## More

[How it works, in detail](docs/details.md):
[the pages](docs/details.md#the-pages),
[answering from the notch](docs/details.md#answering-from-the-notch),
[second opinions](docs/details.md#second-opinion),
[commits that aren't pushed](docs/details.md#not-pushed-yet),
[tonight](docs/details.md#tonight),
[subscriptions](docs/details.md#subscriptions),
[the Google Cloud bill](docs/details.md#google-cloud-bill),
[cleanup](docs/details.md#cleanup),
[where the data comes from](docs/details.md#where-the-data-comes-from),
[known gaps](docs/details.md#known-gaps) and
[checking it](docs/details.md#checking-it).

Topside is one of my [tools](../README.md).

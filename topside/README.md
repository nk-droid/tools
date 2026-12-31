<img src="docs/icon.png" width="80" alt="">

# Topside

**A small Mac app in the notch for the things worth a quick look.** Point at the notch to see your Claude Code and Codex sessions, what got done, what this Mac is running, and what your subscriptions cost.

![Topside opens from the notch and goes through its four pages](docs/topside.gif)

<sub>Drawn with made-up sessions and subscriptions.</sub>

## The four pages

| Page | What you see | What you can do |
|---|---|---|
| **Sessions** | Every open session, its current step, about how long it still takes, what is left to do and what waits for you, and how much of each limit is left | Go to its window, answer Claude's prompts, ask what is pending, get a second opinion from the other tool, snooze or remove what can wait |
| **Summary** | What each project finished today or yesterday, and which ones used the weekly limit | Open a project to see each result |
| **System** | Network speed, disk space, old files and running servers | Test the speed, free up space, open or stop a server |
| **Subscriptions** | Trials, paid plans and free plans by category, what charges next, which projects use each tool, and what Google Cloud really cost | Add one, open its cancel page, note that you cancelled |

## Start it

```bash
./build.sh                   # runs the tests, then builds the app
open dist/Topside.app
```

It needs Apple's command line tools (`xcode-select --install`), and has only been tried on macOS 27.

**Open at login**, the alerts and **Quit** are in the gear menu. Alerts only come while Topside is running, so Open at login is worth turning on.

## Use it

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
| Return | Open it. On Stop and Move to Trash, press it twice |
| A, D | Allow or deny the picked prompt |
| 1 to 9 | Choose an answer |
| S, R | Snooze or remove the picked session that needs you |
| P | Put it back, from the idle ones |
| E | Show what is left in the picked session, and what waits for you. Again to check once more |
| V | Have the other tool review what the picked session changed |
| C, X | Copy the problems it found and open the session, or close what is open under it |
| N | Add a subscription, on that page |
| C | Change the category, on that page |
| T | Test the network speed, on the System page |
| Escape | Close |

If you opened it with the pointer, typing still goes to the app in front until you press an arrow key or the shortcut.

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
| **Google Cloud costs money** | Half, 80% or 95% of a trial credit is used, or a month has its first real charge |

Alerts wait until someone is at the Mac. Each kind can be turned off in the gear menu, except for a snooze or a review you asked for yourself.

## Your data

- Topside reads the files Claude Code and Codex already keep on this Mac, and never sees a login.
- It makes no network requests of its own, except for the speed test you start yourself. For current limits it asks the `claude` and `codex` programs, which use their own login.
- To say what is left, it sends the end of a session's log to the tool that session runs in, so to a company that has seen it already: your messages, what was said, and what each step was for. Never commands, what they printed, or files. For Claude sessions at work it does this by itself while the board is open. **Check what is left by itself** in the gear menu turns that off.
- A review you ask for sends that session's changes to the other tool, so to OpenAI or Anthropic. Files that usually hold passwords or keys are left out of what is sent.
- The Google Cloud bill is read with Google's own `gcloud` and `bq` programs, only after you click Show spending.
- Your subscriptions are in `~/Library/Application Support/Topside/subscriptions.json`. Card numbers are cut down to their last 4 digits.
- Nothing is stopped, moved or allowed without a click or a key press.

## More

[How it works, in detail](docs/details.md):
[the pages](docs/details.md#the-pages),
[answering from the notch](docs/details.md#answering-from-the-notch),
[second opinions](docs/details.md#second-opinion),
[subscriptions](docs/details.md#subscriptions),
[the Google Cloud bill](docs/details.md#google-cloud-bill),
[cleanup](docs/details.md#cleanup),
[where the data comes from](docs/details.md#where-the-data-comes-from),
[known gaps](docs/details.md#known-gaps) and
[checking it](docs/details.md#checking-it).

Topside is one of my [tools](../README.md).

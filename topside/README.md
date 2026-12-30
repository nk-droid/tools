# Topside

**A small Mac app in the notch for the things worth a quick look.** Point at the notch to see your Claude Code and Codex sessions, what got done, what this Mac is running, and what your subscriptions cost.

![Topside opens from the notch and goes through its four pages](docs/topside.gif)

<sub>Drawn with made-up sessions and subscriptions.</sub>

## The four pages

| Page | What you see | What you can do |
|---|---|---|
| **Sessions** | Every open session, what it is doing, whether it needs you, and what is left of each limit | Go to its window, answer Claude's prompts, snooze or remove what can wait |
| **Summary** | What each project finished today or yesterday, and which ones used the weekly limit | Open a project to see each result |
| **System** | Network speed, disk space, old files and running servers | Test the speed, free up space, open or stop a server |
| **Subscriptions** | Trials, paid plans and free plans by category, what charges next, and which projects use each tool | Add one, open its cancel page, note that you cancelled |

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
| N | Add a subscription, on that page |
| C | Change the category, on that page |
| T | Test the network speed, on the System page |
| Escape | Close |

If you opened it with the pointer, typing still goes to the app in front until you press an arrow key or the shortcut.

### Alerts

A note drops out of the notch, without a sound, when:

| Alert | When |
|---|---|
| **A session is done** | It worked for a minute or more, and you didn't stop it yourself |
| **Claude asks something** | It wants permission or an answer, if answering from the notch is on |
| **A snooze is over** | The time you chose for a session is up |
| **Usage is back** | A session stopped because a limit was used up, and there is usage again |
| **The disk is getting full** | Less than 20 GB is free, and again below 8 GB |
| **Something is about to charge** | A trial is ending, or a plan of 3 months or longer renews |

Alerts wait until someone is at the Mac. Each kind can be turned off in the gear menu, except for a snooze you set yourself.

## Your data

- Topside reads the files Claude Code and Codex already keep on this Mac, and never sees a login.
- It makes no network requests of its own, except for the speed test you start yourself. For current limits it asks the `claude` and `codex` programs, which use their own login.
- Your subscriptions are in `~/Library/Application Support/Topside/subscriptions.json`. Card numbers are cut down to their last 4 digits.
- Nothing is stopped, moved or allowed without a click or a key press.

## More

[How it works, in detail](docs/details.md):
[the pages](docs/details.md#the-pages),
[answering from the notch](docs/details.md#answering-from-the-notch),
[subscriptions](docs/details.md#subscriptions),
[cleanup](docs/details.md#cleanup),
[where the data comes from](docs/details.md#where-the-data-comes-from),
[known gaps](docs/details.md#known-gaps) and
[checking it](docs/details.md#checking-it).

Topside is one of my [tools](../README.md).

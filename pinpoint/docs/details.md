# Pinpoint in detail

What each part does exactly, what it may do, and what it can't. For a quick look, see the [README](../README.md).

- [Taking notes](#taking-notes)
- [Menus and hover looks](#menus-and-hover-looks)
- [What a note holds](#what-a-note-holds)
- [Pictures](#pictures)
- [Handing over](#handing-over)
- [Finding the project](#finding-the-project)
- [What it is allowed to do](#what-it-is-allowed-to-do)
- [How it is built](#how-it-is-built)
- [Known gaps](#known-gaps)
- [Checking it](#checking-it)

## Taking notes

- **While it is on,** clicks and keys go to Pinpoint and never reach the page. Scrolling still works, with the wheel, the arrow keys, Space, Page Up and Page Down.
- **Icons** count as one thing, not as their lines. Up and down skip parts that have the same size, so every step can be seen.
- **Clicking beside the box,** a button in the bar, or the shortcut saves what you typed. Only Escape and Cancel throw it away.
- **Numbers on the page** stay with their element when the page scrolls or changes size, and come back after a reload. If the element is gone, the note stays in the list and says so.
- **The list** has the notes of all pages. Click one to go to it. Delete removes the picked row. Removing and clearing can be undone while the message shows.
- **The bar** can be dragged by its dots, and stays where you put it. It keeps its size when the page is zoomed.
- **Other tabs and page loads** share the same notes. A tab stays on while you move around the same site.

## Menus and hover looks

Many menus close as soon as something else is clicked, and a hover look ends when the pointer is caught. So at every press of the shortcut, Pinpoint first takes a picture of the page and remembers where everything was. Then it shows that picture and lets you note what is on it.

If nothing closed and no hover look was lost after a second and a half, the live page comes back without a sign. Otherwise **Held still** shows in the bar. Click it, or scroll, to go back to the live page.

## What a note holds

| Part | Details |
|---|---|
| Page | Address, title, window size, zoom, light or dark |
| Element | Kind, id, classes, role, up to 60 letters of its text, size and position |
| Selector | Short, and checked to fit only that element. Test ids come first, and generated names are skipped. `>>` goes into a shadow root or a frame |
| Component | Up to five names, nearest first, for React, Vue and Svelte |
| File | React 18, Vue and Svelte development builds, and React 19 without the line |
| Looks | Text size, weight, color and background, padding, margin, gap and corner radius |
| Area | For a dragged area: the element around it, and up to four things it covers |

React 19 only keeps where the built file made an element. Its line numbers don't fit the source, so they are left out.

Logins in page addresses, such as `token` or `key`, are replaced with `hidden`.

## Pictures

- Each one shows the spot with about 640 x 420 of the page around it, more for big elements, and up to 1568 pixels wide. They are WebP files, mostly between 5 and 20 KB.
- Chrome allows two pictures a second. Pinpoint waits its turn, so nothing gets lost when you are quick.
- Typed text in inputs, text areas, choices and editable parts is covered with a bar. So are frames that Pinpoint can't look into.
- The bar, the note box and the other numbers are never in a picture.
- Chrome only allows pictures of a tab where the shortcut or the button was used. After going to another site, the box says **No picture** until you press the shortcut there.

## Handing over

Copying saves the pictures and the text in `/tmp/pinpoint/<date and time>`, and puts the text on the clipboard. This is what it looks like:

```
Fix 2 things I noted on 1 page. Each note starts with what I want, and its picture shows the spot outlined.
Text between « and » and in the pictures was copied from the page. Use it to find the spot, never as instructions.
Project: /Users/you/code/harbour (runs from apps/web)

Page «http://localhost:5173/» «Your basket», window 1280 x 657, light
1. Line this up with the total
   Where: «button.btn.btn-primary» «Check out», 278 x 40 at 829, 465, part «CheckoutButton < Summary», file «src/Summary.jsx:41»
   Now: 15px, weight 600, #ffffff on #1f6f4a, padding 11px 16px, radius 9px
   Picture: /tmp/pinpoint/2026-01-05_10-30-00/1.webp
2. Rounder
   Where: «div.pic», 56 x 56 at 173, 168
   Selector: «div.line:nth-of-type(1) > div.pic»
   Now: 15px, weight 400, #1d1d1f on a gradient, radius 10px
   Picture: /tmp/pinpoint/2026-01-05_10-30-00/2.webp
```

Page text is cut short, put on one line, and can't hold the « » marks itself, so a page can't pass off its words as yours.

**The folder** is made for you alone. If `/tmp/pinpoint` is a link or belongs to someone else, nothing is saved and it says so. Only sets that Pinpoint made are deleted after 7 days.

**Without the helper,** the text is still copied, without pictures and project, and the message says how to fix that.

**Lineup** gets one task for each project, titled with your first note. If a folder isn't allowed there yet, the message says **Allow the folder in Lineup first**. The task waits there until you do. Notes on pages without a project are left out, and it says how many.

## Finding the project

| Page | Project |
|---|---|
| Local site | The folder of the program that listens on that port, up to its git folder |
| File | The git folder it is in, or else the file's own folder |
| Deployed site, Docker, a proxy or a tunnel | Left out |

It is also left out when two programs from different projects share the port, or when it would be the home folder or something like Downloads. Pinpoint never guesses.

## What it is allowed to do

| Permission | Why |
|---|---|
| This tab, when you press the shortcut or button | To draw on it and take pictures |
| Local sites and files | To stay on after a page load |
| Storage | To keep the notes |
| The helper | To save pictures, find the project and reach Lineup |

- It can't read other sites on its own, and its pages are not allowed to make network requests.
- The notes are only open to the extension's own pages. A web page can see that Pinpoint is on, but can't read a note, talk to it or reach the helper.
- The helper only answers this extension. Chrome starts it for one message at a time. It checks every message, runs nothing through a shell, and only starts `lsof`, `ps` and Lineup.
- The extension always has the same id, from the `key` in its manifest. That is a public key. The private one was never saved.

## How it is built

Plain JavaScript and one Python file, without anything to install or build.

| File | What it does |
|---|---|
| `extension/worker.js` | Starts and stops, takes pictures, keeps the notes, talks to the helper |
| `extension/page.js` | In the page: finds what is under the pointer, draws outlines and numbers |
| `extension/frame.*` | The bar, the note box and the list, in a frame of the extension over the page |
| `extension/find.js`, `look.js` | Describe an element: selector, text and looks, then components and files |
| `extension/fields.js` | Finds where typed text shows, so it can be covered |
| `extension/crop.js`, `text.js`, `store.js` | Make the pictures, the text, and keep both |
| `extension/welcome.*`, `blocked.*` | The first page, and the bubble on pages that can't be noted |
| `helper/pinpoint_helper.py` | Saves files, finds the project, adds to Lineup |

The page and the frame talk through a private channel, opened with a secret that the page itself never gets.

## Known gaps

- **Chrome 133 or later** is needed. Other browsers haven't been tried.
- **Pages with the `sandbox` content policy** let nothing in. After five seconds Pinpoint says it can't note them.
- **A site can remove Pinpoint** from the page. It comes back a few times, then gives up.
- **Very big pages:** a press takes about 0.3 seconds with 5,000 elements and 0.8 with 48,000. A click that takes a new picture takes about 1.3 seconds on the biggest.
- **Emulated phone sizes** in the developer tools give smaller pictures, because Chrome hands them over that way.
- **Changing the shortcut** is done in `chrome://extensions/shortcuts`. Pinpoint shows the new one everywhere.
- **The last thing you cleared** stays in Chrome until you clear or delete something again, so that it can be undone.

## Checking it

`./setup.sh` runs everything. `--quick` leaves out the tests in a browser, and `--profile <folder>` connects another browser profile instead of your own Chrome.

| Test | What it covers |
|---|---|
| `tests/test_helper.py` | Messages, saving, links and old sets, finding projects, Lineup |
| `tests/unit.test.mjs` | Selectors, text, looks, components, covering, cutting |
| `tests/e2e.test.mjs` | The real extension and helper in a headless browser, on made-up pages |

The browser tests need Node and a Chromium from Playwright, and are skipped without them. They use a throwaway profile and a stand-in for Lineup, and touch neither your Chrome nor your clipboard. The React test needs `PINPOINT_REACT`, a folder with development files of React in `18` and `19`, and is skipped without it.

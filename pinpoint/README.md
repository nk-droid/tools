<img src="docs/icon.png" width="80" alt="">

# Pinpoint

**Notes on web pages, handed to Claude in one go.** Press a shortcut, click what should change, type it, and carry on over other pages and sizes. Then copy everything: Claude gets your words, a picture of each spot, and what it needs to find the code.

It works on local sites, files, React apps and deployed sites, in Google Chrome on a Mac.

![A button, an area, a whole row and an open menu get a note, and one note is changed. Another page gets one at the size of a phone. Claude gets all five with pictures, and then they are added to Lineup](docs/pinpoint.gif)

<sub>A made-up shop page.</sub>

## Set it up

```bash
./setup.sh                   # runs the tests, then connects the helper to Chrome
```

1. Open `chrome://extensions` and switch on **Developer mode** (top right).
2. Click **Load unpacked** and choose the `extension` folder in here.
3. For pages opened from a file, click **Details** on Pinpoint and switch on **Allow access to file URLs**.

A page opens that shows the shortcut and says whether everything works. Keep this folder where it is, or run `./setup.sh` again after moving it.

To take it out, run `./setup.sh --remove`, then remove Pinpoint in `chrome://extensions`.

## Use it

**Control + Shift + N** starts it, and so does the toolbar button.

| To | Do this |
|---|---|
| Note something | Click it, type, press Return |
| Note spacing or alignment | Drag over the area |
| Take the part around it, or inside it | Arrow up or down before you type, or the arrows in the box |
| Start a new line | Shift + Return |
| Change or delete a note | Click its number on the page |
| Note an open menu or a hover look | Click **Use page**, open it, then press the shortcut |
| See all notes, on every page | Click the number of notes in the bar |
| Hand them over | **Copy for Claude**, then paste |
| Make it a task for later | **Add to Lineup**, then choose Claude or Codex |
| Stop | Escape, or the shortcut again. Notes stay until you clear them |

**Add to Lineup** shows when Lineup is on this Mac. It needs a page that runs from a project here, so it knows which folder to work in.

## What Claude gets

- Your words first, then the element, its size and position, a selector, and its colors, type and spacing.
- React component names, and the source file, when the page is a development build.
- The project folder, for local sites and files.
- A picture of each spot, outlined and numbered, with some of the page around it.

## Your data

| What | Where |
|---|---|
| Notes and their pictures | In Chrome on this Mac, until you clear them |
| What was handed over | `/tmp/pinpoint`, readable only by you. Sets older than 7 days go the next time you copy |

- Pinpoint makes no network requests, and only looks at a page after you start it there.
- What is typed into fields is never noted, and is covered in the pictures. Other text on the page is not, so look before you note a page with private things on it.

## What it can't do yet

- Work on Chrome's own pages, the Chrome Web Store, or pages that failed to load.
- Follow you to another site on its own. Press the shortcut there once.
- See inside a frame from another site. It is noted as one block and covered in the picture.
- Give the line number in React 19, only the file. React 18 gives both.

More in [docs/details.md](docs/details.md): how each part works, what it is allowed to do, and how it is tested.

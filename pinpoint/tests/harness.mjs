// A browser with the real extension, the real helper and a made-up home folder. Nothing outside a temporary folder is touched.
import { spawn } from 'node:child_process'
import { chmodSync, mkdirSync, mkdtempSync, realpathSync, rmSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { dirname, join } from 'node:path'
import { fileURLToPath } from 'node:url'
import { launch, sleep, until } from './browser.mjs'

export const here = dirname(fileURLToPath(import.meta.url)), extension = join(here, '../extension'), helperDir = join(here, '../helper')

/** Starts Lineup's stand-in: it writes down what it was given and answers as the contract says. */
const fakeLineup = log => `#!/usr/bin/python3 -I
import json, os, sys
a = sys.argv[1:]
get = lambda n: a[a.index(n) + 1]
json.dump({"args": a, "text": open(get("--file")).read(), "files": sorted(os.listdir(get("--attach"))), "env": sorted(os.environ)}, open(${JSON.stringify(log)}, "w"))
mode = open(${JSON.stringify(log + '.mode')}).read()
if mode == "fail":
    sys.stderr.write("Lineup can't read that folder\\n"); sys.exit(1)
print(json.dumps({"id": "t1", "state": mode}))
`

export async function begin(file, { helper = true, lineup = true, args = [] } = {}) {
  const home = realpathSync(mkdtempSync(join(tmpdir(), 'pinpoint-test-'))), profile = join(home, 'profile'), out = join(home, 'out'), project = join(home, 'code/harbour'), web = join(project, 'apps/web')
  for (const d of [profile, join(profile, 'NativeMessagingHosts'), web, join(project, '.git'), join(home, 'bin')]) mkdirSync(d, { recursive: true })
  const log = join(home, 'lineup.json')
  writeFileSync(log + '.mode', 'waiting')
  if (lineup) {
    const program = join(home, 'bin/Lineup'), at = join(home, 'Library/Application Support/Lineup')
    writeFileSync(program, fakeLineup(log))
    chmodSync(program, 0o755)
    mkdirSync(at, { recursive: true })
    writeFileSync(join(at, 'command-path'), program + '\n')
  }
  if (helper) {
    // The real helper, only with another place for its files.
    const start = join(home, 'bin/helper')
    writeFileSync(start, `#!/usr/bin/python3 -I\nimport sys\nsys.dont_write_bytecode = True\nsys.path.insert(0, ${JSON.stringify(helperDir)})\nimport pinpoint_helper as h\nh.BASE = ${JSON.stringify(out)}\nh.main()\n`)
    chmodSync(start, 0o755)
    writeFileSync(join(profile, 'NativeMessagingHosts/local.pinpoint.json'), JSON.stringify({ name: 'local.pinpoint', description: 'test', path: start, type: 'stdio', allowed_origins: ['chrome-extension://kkkonjagpccdamffidhpjlpimbfmepap/'] }))
  }
  const server = spawn(process.execPath, [join(here, 'pages.mjs')], { cwd: web, stdio: ['pipe', 'pipe', 'inherit'] })
  const port = Number(await new Promise(r => server.stdout.once('data', d => r(String(d)))))
  const browser = await launch({ file, profile, env: { HOME: home }, args: ['--host-resolver-rules=MAP shop.test 127.0.0.1', ...args] })
  const { id } = await browser.send('Extensions.loadUnpacked', { path: extension })
  const worker = await browser.attach((await until('the worker', async () => (await browser.targets()).find(t => t.type === 'service_worker' && t.url.includes(id)))).targetId)
  await until('the extension', () => worker.run('typeof chrome !== "undefined" && !!chrome.tabs && !!chrome.scripting'))

  const url = path => `http://localhost:${port}${path}`
  const notes = () => worker.run('chrome.storage.local.get("notes").then(r => r.notes ?? [])')
  /** The extension's frame inside a page. */
  async function frame(page) {
    const t = await until('the bar', async () => {
      const mine = (await browser.targets()).filter(t => t.type === 'iframe' && t.url === `chrome-extension://${id}/frame.html`)
      for (const m of mine) {
        const f = await browser.attach(m.targetId).catch(() => null)
        if (f && await f.run('chrome.tabs.getCurrent().then(t => t?.id)').catch(() => null) === page.tab) return f
      }
    })
    await until('the bar to show', () => t.run('!document.getElementById("bar").hidden && document.getElementById("count").children.length > 0'))
    await sleep(120)      // until the browser sends clicks to it
    return t
  }
  /** Presses the toolbar button, which Chrome treats the same as the shortcut. */
  async function press(page, wait = true) {
    await browser.send('Extensions.triggerAction', { id, targetId: page.tabTarget })
    if (!wait) return
    return page.frame = await frame(page)
  }
  /** What the page's side drew, read through the closed shadow root. */
  async function drawn(page) {
    const { root } = await page.send('DOM.getDocument', { depth: -1, pierce: true })
    let host
    const walk = n => { if (n.localName === 'pinpoint-notes') host = n; for (const c of [...n.children ?? [], ...n.shadowRoots ?? []]) if (!host) walk(c) }
    walk(root)
    if (!host) return null
    const attrs = n => Object.fromEntries((n.attributes ?? []).reduce((a, v, i, l) => i % 2 ? a : [...a, [v, l[i + 1]]], [])), all = []
    const every = n => { all.push(n); for (const c of [...n.children ?? [], ...n.shadowRoots ?? []]) every(c) }
    every(host)
    const box = n => { const m = /translate\(([-\d.]+)px, ([-\d.]+)px\)/.exec(attrs(n).style ?? ''); return m && { x: +m[1], y: +m[2], w: parseFloat(/width: ([\d.]+)/.exec(attrs(n).style)?.[1]), h: parseFloat(/height: ([\d.]+)/.exec(attrs(n).style)?.[1]) } }
    const of = c => all.filter(n => (attrs(n).class ?? '').split(' ').includes(c)), shown = n => !('hidden' in attrs(n))
    return {
      outline: of('outline').filter(shown).map(box)[0] ?? null,
      label: of('tag').filter(shown).map(n => n.children.map(c => c.children?.[0]?.nodeValue).join(' '))[0] ?? null,
      still: all.some(n => n.localName === 'canvas' && shown(n)),
      pins: of('pin').filter(shown).map(n => ({ n: n.children[0].nodeValue, ...box(n) }))
    }
  }
  const rect = (page, selector) => page.run(s => { const r = document.querySelector(s).getBoundingClientRect(); return { x: r.x, y: r.y, w: r.width, h: r.height, cx: r.x + r.width / 2, cy: r.y + r.height / 2 } }, selector)
  /** Clicks a spot and waits for the note box. */
  async function pick(page, x, y) {
    if (typeof x === 'string') ({ cx: x, cy: y } = await rect(page, x))
    await page.click(x, y)
    await until('the note box', () => page.frame.run('!document.getElementById("note").hidden'))
  }
  async function note(page, words, ...where) {
    const n = (await notes()).length
    await pick(page, ...where)
    await page.frame.type(words)
    await page.frame.key('Enter')
    await until('the note to be saved', async () => (await notes()).length > n)
    return (await notes()).at(-1)
  }
  const tap = (page, id_) => page.frame.run(i => document.getElementById(i).click(), id_)
  const message = page => page.frame.run(`(() => { const m = document.getElementById('message'); return m.hidden ? null : { kind: m.className.replace('panel ', ''), title: m.querySelector('b').textContent, more: m.querySelector('div span').textContent } })()`)
  /** What is on this browser's own clipboard. The headless one never touches the Mac's. */
  async function clipboard() {
    const p = await browser.page(url('/second'))
    await p.run(() => { document.body.innerHTML = '<textarea id="t"></textarea>'; document.getElementById('t').focus() })
    await p.send('Input.dispatchKeyEvent', { type: 'keyDown', key: 'v', code: 'KeyV', modifiers: 4, windowsVirtualKeyCode: 86, commands: ['paste'] })
    await sleep(80)
    const v = await p.run('document.getElementById("t").value')
    await p.close()
    return v
  }
  return {
    id, browser, worker, url, port, home, out, project, log, notes, frame, press, drawn, rect, pick, note, tap, message, clipboard,
    async open(path) {
      const ids = () => worker.run('chrome.tabs.query({}).then(l => l.map(t => t.id))'), before = await ids(), p = await browser.page(path.includes(':') ? path : url(path))
      p.tab = (await ids()).find(i => !before.includes(i))
      return p
    },
    clear: () => worker.run('chrome.storage.local.clear().then(() => 1)'),
    async close() { await browser.close(); server.kill(); rmSync(home, { recursive: true, force: true, maxRetries: 5, retryDelay: 100 }) }
  }
}

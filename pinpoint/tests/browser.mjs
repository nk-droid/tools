// Drives a headless Chromium through its debugging pipe, with nothing to install.
import { spawn } from 'node:child_process'
import { existsSync, mkdtempSync, readdirSync, rmSync } from 'node:fs'
import { homedir, tmpdir } from 'node:os'
import { join } from 'node:path'

/** The newest Chromium that Playwright has put on this Mac, or the one in PINPOINT_BROWSER. */
export function findBrowser() {
  if (process.env.PINPOINT_BROWSER) return process.env.PINPOINT_BROWSER
  const root = join(homedir(), 'Library/Caches/ms-playwright')
  if (!existsSync(root)) return null
  const builds = readdirSync(root).filter(n => /^chromium-\d+$/.test(n)).sort((a, b) => b.slice(9) - a.slice(9))
  for (const b of builds) for (const arch of ['chrome-mac-arm64', 'chrome-mac-x64', 'chrome-mac'])
    for (const app of ['Google Chrome for Testing', 'Chromium']) {
      const file = join(root, b, arch, app + '.app/Contents/MacOS', app)
      if (existsSync(file)) return file
    }
  return null
}

export const sleep = ms => new Promise(r => setTimeout(r, ms))

/** Waits until the function gives something, for at most 8 seconds. */
export async function until(what, f, ms = 8000) {
  const end = Date.now() + ms
  let last
  while (Date.now() < end) {
    try { const v = await f(); if (v) return v } catch (e) { last = e }
    await sleep(40)
  }
  throw new Error('Waited too long for ' + what + (last ? ': ' + last.message : ''))
}

export async function launch({ file, profile, env, args = [] }) {
  const dir = profile ?? mkdtempSync(join(tmpdir(), 'pinpoint-browser-'))
  const child = spawn(file, ['--headless=new', '--remote-debugging-pipe', '--enable-unsafe-extension-debugging', `--user-data-dir=${dir}`,
    '--no-first-run', '--no-default-browser-check', '--disable-background-networking', '--disable-component-update', '--disable-sync',
    '--use-mock-keychain', '--password-store=basic', '--mute-audio', '--window-size=1280,800', ...args, 'about:blank'],
  { stdio: ['ignore', 'ignore', process.env.PINPOINT_LOG ? 'inherit' : 'ignore', 'pipe', 'pipe'], env: { ...process.env, ...env } })
  let next = 0, buffer = ''
  const waiting = new Map(), sessions = new Map(), listeners = new Set()
  child.stdio[4].on('data', chunk => {
    buffer += chunk
    for (let end; (end = buffer.indexOf('\0')) >= 0;) {
      const m = JSON.parse(buffer.slice(0, end))
      buffer = buffer.slice(end + 1)
      if (m.id) {
        const w = waiting.get(m.id)
        waiting.delete(m.id)
        if (m.error) w.no(new Error(`${w.method}: ${m.error.message}`)); else w.ok(m.result)
      } else for (const l of listeners) l(m)
    }
  })
  child.on('exit', () => { for (const w of waiting.values()) w.no(new Error('The browser is gone')) })
  const send = (method, params = {}, sessionId) => new Promise((ok, no) => {
    const id = ++next, late = setTimeout(() => { waiting.delete(id); no(new Error(`${method} took too long`)) }, 15000)
    waiting.set(id, { ok: v => { clearTimeout(late); ok(v) }, no: e => { clearTimeout(late); no(e) }, method })
    child.stdio[3].write(JSON.stringify({ id, method, params, sessionId }) + '\0')
  })
  const targets = async () => (await send('Target.getTargets', { filter: [{}] })).targetInfos

  /** A page, a frame of the extension or its worker. */
  async function attach(targetId) {
    if (sessions.has(targetId)) return sessions.get(targetId)
    const { sessionId } = await send('Target.attachToTarget', { targetId, flatten: true })
    const call = (m, p) => send(m, p, sessionId)
    const t = {
      targetId, sessionId, send: call,
      on: f => listeners.add(m => { if (m.sessionId === sessionId) f(m) }),
      async run(f, ...a) {
        const expression = typeof f === 'string' ? f : `(${f})(...${JSON.stringify(a)})`
        const r = await call('Runtime.evaluate', { expression, awaitPromise: true, returnByValue: true, userGesture: true })
        if (r.exceptionDetails) throw new Error(r.exceptionDetails.exception?.description ?? r.exceptionDetails.text)
        return r.result.value
      },
      async go(url) {
        await call('Page.enable')
        const r = await call('Page.navigate', { url })
        if (r.errorText) throw new Error(r.errorText)
        await until('the page', () => t.run(u => document.readyState === 'complete' && location.href !== 'about:blank', url))
      },
      async mouse(type, x, y, more) {
        await call('Input.dispatchMouseEvent', { type, x, y, button: type === 'mouseMoved' && !more?.buttons ? 'none' : 'left', clickCount: type === 'mouseMoved' ? 0 : 1, ...more })
      },
      async click(x, y) {
        await t.mouse('mouseMoved', x, y)
        await t.mouse('mousePressed', x, y, { buttons: 1 })
        await t.mouse('mouseReleased', x, y)
      },
      async drag(x, y, x2, y2) {
        await t.mouse('mouseMoved', x, y)
        await t.mouse('mousePressed', x, y, { buttons: 1 })
        for (let i = 1; i <= 5; i++) await t.mouse('mouseMoved', x + (x2 - x) * i / 5, y + (y2 - y) * i / 5, { buttons: 1, button: 'left' })
        await t.mouse('mouseReleased', x2, y2)
      },
      wheel: (x, y, deltaY) => call('Input.dispatchMouseEvent', { type: 'mouseWheel', x, y, deltaX: 0, deltaY }),
      async key(key, modifiers = 0) {
        const code = { Enter: 13, Escape: 27, ArrowUp: 38, ArrowDown: 40, ArrowLeft: 37, ArrowRight: 39, Tab: 9, Backspace: 8 }[key] ?? (/^[a-z0-9 ]$/i.test(key) ? key.toUpperCase().charCodeAt(0) : 0)
        const text = key === 'Enter' ? '\r' : key.length === 1 ? key : undefined
        const p = { key, code: key.length === 1 ? 'Key' + key.toUpperCase() : key, windowsVirtualKeyCode: code, modifiers }
        await call('Input.dispatchKeyEvent', { type: text ? 'keyDown' : 'rawKeyDown', text, ...p })
        await call('Input.dispatchKeyEvent', { type: 'keyUp', ...p })
      },
      async type(text) { for (const c of text) await t.key(c === '\n' ? 'Enter' : c, c === '\n' ? 8 : 0) },
      picture: async () => Buffer.from((await call('Page.captureScreenshot', { format: 'png' })).data, 'base64'),
      close: () => send('Target.closeTarget', { targetId })
    }
    sessions.set(targetId, t)
    return t
  }
  return {
    send, targets, attach, dir, pid: child.pid,
    page: async url => {
      const before = new Set((await targets()).map(t => t.targetId))
      const t = await attach((await send('Target.createTarget', { url: 'about:blank' })).targetId)
      t.tabTarget = (await targets()).find(x => x.type === 'tab' && !before.has(x.targetId))?.targetId
      if (url) await t.go(url)
      return t
    },
    async close() {
      if (child.exitCode === null) {
        const gone = new Promise(r => child.once('exit', r))
        send('Browser.close').catch(() => {})
        await Promise.race([gone, sleep(4000)])
        if (child.exitCode === null) { child.kill('SIGKILL'); await gone }
      }
      if (!profile) rmSync(dir, { recursive: true, force: true, maxRetries: 5, retryDelay: 100 })
    }
  }
}

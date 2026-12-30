// Starts and stops Pinpoint in a tab, takes the pictures, keeps the notes and talks to the helper.
import { look } from './look.js'
import { fields, covered } from './fields.js'
import * as store from './store.js'

const helper = 'local.pinpoint', me = chrome.runtime.getURL('').slice(0, -1)
const held = new Map()          // the page as it was when it was held still, until its frame has picked it up
let lastPicture = 0

chrome.storage.local.setAccessLevel({ accessLevel: 'TRUSTED_CONTEXTS' })

// ---- Tabs that are being noted: { mode: 'note' or 'use', token, needsPress }

const key = id => `tab${id}`
const state = async id => (await chrome.storage.session.get(key(id)))[key(id)]
const setState = async (id, more) => chrome.storage.session.set({ [key(id)]: { ...await state(id), ...more } })
const forget = id => chrome.storage.session.remove(key(id))
const tell = (id, m) => chrome.tabs.sendMessage(id, m, { frameId: 0 })

const inject = id => chrome.scripting.executeScript({ target: { tabId: id }, files: ['find.js', 'page.js'] })
const partsOf = (id, paths) => chrome.scripting.executeScript({ target: { tabId: id }, world: 'MAIN', func: look, args: [paths] }).then(r => clean(r[0].result), () => ({}))
const coverOf = id => chrome.scripting.executeScript({ target: { tabId: id, allFrames: true }, func: fields }).then(covered)

/** The page's own side can be changed by the page, so only plain short text is taken from it. */
function clean(found) {
  const text = (v, n) => typeof v === 'string' ? v.slice(0, n) : undefined, out = {}
  for (const [path, i] of Object.entries(found ?? {}).slice(0, 7000)) {
    if (!i || !/^[\dfs/]*$/.test(path)) continue
    out[path] = { parts: (Array.isArray(i.parts) ? i.parts : []).slice(0, 5).map(p => text(p, 60)).filter(Boolean), file: text(i.file, 200), line: Number.isInteger(i.line) ? i.line : undefined }
  }
  return out
}

/** Chrome allows two pictures a second, and only of a tab where the shortcut or button was used. */
async function picture(id, again = true) {
  const now = Date.now()
  lastPicture = Math.max(now, lastPicture + 520)
  if (lastPicture > now) await new Promise(r => setTimeout(r, lastPicture - now))
  const tab = await chrome.tabs.get(id)
  if (!tab.active) return null
  try {
    const [data, cover] = await Promise.all([chrome.tabs.captureVisibleTab(tab.windowId, { format: 'png' }), coverOf(id)])
    return (await chrome.tabs.get(id)).active ? { data, cover } : null
  } catch (e) {
    if (again && /quota/i.test(e.message)) return picture(id, false)
    if (/activeTab/.test(e.message)) await setState(id, { needsPress: true })
    return null
  }
}

async function press(tab) {
  const id = tab.id, old = await state(id)
  try {
    await inject(id)
  } catch {
    return refuse(tab)
  }
  const open = await tell(id, { t: 'open?' })
  if (open && old?.mode === 'note' && !old.needsPress) return stop(id)
  await setState(id, { mode: 'note', needsPress: false })
  if (open) await tell(id, { t: 'hush', on: true })
  await tell(id, { t: 'hold' })
  held.set(id, Promise.all([picture(id), partsOf(id, null)]).then(([shot, parts]) => shot && { ...shot, parts }))
  await tell(id, { t: open ? 'again' : 'start' })
}

async function stop(id) {
  await chrome.runtime.sendMessage({ t: 'ending', tab: id }).catch(() => {})
  await forget(id)
  held.delete(id)
  await tell(id, { t: 'leave' }).catch(() => {})
}

/** Says why a page can't be noted, in a small bubble at the toolbar button. */
async function refuse(tab, why) {
  why ??= tab.url?.startsWith('file:') && !await chrome.extension.isAllowedFileSchemeAccess() ? 'files' : 'chrome'
  await chrome.action.setPopup({ tabId: tab.id, popup: `blocked.html?${why}` })
  try { await chrome.action.openPopup({ windowId: tab.windowId }) } catch {
    await chrome.action.setBadgeText({ tabId: tab.id, text: '!' })
    await chrome.action.setTitle({ tabId: tab.id, title: 'Pinpoint can\'t note this page' })
  }
  await chrome.action.setPopup({ tabId: tab.id, popup: '' })
}

chrome.action.onClicked.addListener(press)
chrome.tabs.onRemoved.addListener(id => { held.delete(id); forget(id) })
/** Goes on after a page load in the same tab, as long as Chrome lets it. */
chrome.tabs.onUpdated.addListener(async (id, change) => {
  if (!change.status || !await state(id)) return
  try {
    await inject(id)
    if (await state(id)) await tell(id, { t: 'start' })
  } catch {
    if (change.status === 'complete') await forget(id)
  }
})
chrome.tabs.onZoomChange.addListener(async z => { if (await state(z.tabId)) chrome.runtime.sendMessage({ t: 'zoom', tab: z.tabId, zoom: z.newZoomFactor }).catch(() => {}) })

chrome.runtime.onInstalled.addListener(({ reason }) => { if (reason === 'install') chrome.tabs.create({ url: 'welcome.html' }) })
async function badge() {
  const n = (await store.read()).length
  await chrome.action.setBadgeBackgroundColor({ color: '#ff9f2e' })
  await chrome.action.setBadgeText({ text: n ? String(n) : '' })
}
chrome.storage.local.onChanged.addListener(c => { if (c.notes) badge() })
badge()

// ---- What the extension's own pages can ask for

async function ask(message) {
  try {
    return await chrome.runtime.sendNativeMessage(helper, message)
  } catch (e) {
    return { ok: false, missing: /not found|forbidden/i.test(e.message), error: /not found|forbidden/i.test(e.message) ? 'The helper isn\'t set up' : 'The helper stopped. Run ./setup.sh again in the pinpoint folder' }
  }
}

/** The project behind a page of this Mac. Asked once a minute for each server, as another one can take its place. */
const projects = new Map(), adding = new Set()
function projectOf(url) {
  const u = new URL(url), file = u.protocol === 'file:', from = file ? url : u.origin
  if (!file && !/^(localhost|127\.0\.0\.1|\[::1\]|.+\.localhost)$/.test(u.hostname)) return null
  if (!(projects.get(from)?.at > Date.now() - 60000)) projects.set(from, { at: Date.now(), found: ask({ op: 'project', url }).then(r => r.ok && r.folder ? { folder: r.folder, inside: r.inside } : null) })
  return projects.get(from).found
}
async function findProject(note) {
  const project = await projectOf(note.page.url)
  if (project) await store.change(note.id, { project })
}

const does = {
  hello: async (m, id) => ({ ...await state(id), id, zoom: await chrome.tabs.getZoom(id), keys: (await chrome.commands.getAll())[0]?.shortcut || '' }),
  held(m, id) { const h = held.get(id); held.delete(id); return h },
  async capture(m, id) {
    const [shot, parts] = await Promise.all([picture(id), partsOf(id, m.paths)])
    return { shot, parts }
  },
  parts: (m, id) => partsOf(id, m.paths),
  mode: (m, id) => setState(id, { mode: m.mode }),
  stop: (m, id) => stop(id),
  go: (m, id) => /^(https?|file):/.test(m.url) ? chrome.tabs.update(id, { url: m.url }) : null,
  setup: () => chrome.tabs.create({ url: 'welcome.html' }),
  add(m) {
    const stored = store.add(m.note, m.picture), more = stored.then(() => findProject(m.note)).finally(() => adding.delete(more))
    adding.add(more)
    more.catch(() => {})
    return stored
  },
  settled: () => Promise.allSettled(adding).then(() => null),
  change: m => store.change(m.id, m.more),
  remove: m => store.remove(m.ids),
  undo: () => store.undo(),
  pictures: m => store.pictureOf(m.ids),
  helper: m => ask(m.message)
}

chrome.runtime.onMessage.addListener((m, sender, answer) => {
  const id = sender.tab?.id
  if (sender.id !== chrome.runtime.id || !m) return
  if (sender.origin === me) {
    if (!Object.hasOwn(does, m.t)) return
    Promise.resolve(does[m.t](m, id)).then(v => answer({ v: v ?? null }), e => answer({ error: e.message }))
    return true
  }
  // From inside a web page only these are taken, and none of them gives a note away.
  if (m.t === 'token' && sender.frameId === 0) { state(id).then(s => s && setState(id, { token: String(m.token) })).then(() => answer(true)); return true }
  if (m.t === 'on?' && sender.frameId === 0) { state(id).then(s => answer(!!s)); return true }
  if (m.t === 'lost' && sender.frameId === 0) state(id).then(s => s && tell(id, { t: 'start' })).catch(() => {})
  if (m.t === 'stuck' && sender.frameId === 0) state(id).then(s => s && forget(id).then(() => refuse(sender.tab, 'closed'))).catch(() => {})
})

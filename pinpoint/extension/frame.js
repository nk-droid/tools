// The interface: the bar, the note box and the list. It runs in the extension's own frame, so the page sees none of it.
import { cut, drawMark, fromBase64 } from './crop.js'
import { notesText, titleFor } from './text.js'

const $ = id => document.getElementById(id), root = document.documentElement
const icon = name => { const s = document.createElementNS('http://www.w3.org/2000/svg', 'svg'), u = document.createElementNS('http://www.w3.org/2000/svg', 'use'); u.setAttribute('href', '#i-' + name); s.append(u); return s }
const make = (kind, className = '', text = '') => { const e = document.createElement(kind); e.className = className; e.textContent = text; return e }
const plural = (n, one) => `${n} ${one}${n === 1 ? '' : 's'}`
async function ask(t, more) {
  const r = await chrome.runtime.sendMessage({ t, ...more })
  if (r?.error) throw new Error(r.error)
  return r?.v
}

let port, tab, zoom = 1, scale = 1, keys = ''
let sight = null            // the part of the window that can be seen, after a pinch on the trackpad
let mode = 'note', notes = [], page = null, foundIds = null
let still = null            // { image, cover, parts }: the page as it was held still
let box = null              // the note being written: { id, spot, shot, parts }
let lineup = false
let busy = false            // the notes are being handed over
let picking = false         // the picture of a spot is being taken

const mine = () => notes.filter(n => n.page.url === page?.url)
const numberOf = id => notes.findIndex(n => n.id === id) + 1

// ---- The bar

function render() {
  const n = notes.length, wide = view().w / scale, tight = wide < 620 || wide < 700 && (lineup || still?.matters)
  root.classList.toggle('using', mode === 'use')
  root.classList.toggle('tight', tight)
  $('count').hidden = !n
  $('hint').hidden = !!n || mode === 'use'
  $('count').firstChild.textContent = n
  $('count').children[1].textContent = n === 1 ? 'note' : 'notes'
  $('count').title = 'Show the notes'
  $('still').hidden = !still?.matters
  $('use').lastChild.textContent = mode === 'use' ? 'Take notes' : 'Use page'
  $('use').title = mode === 'use' ? 'Go back to noting' : 'Click and type in the page as usual, then come back'
  $('use').querySelector('use').setAttribute('href', mode === 'use' ? '#i-pin' : '#i-hand')
  $('copy').disabled = !n || busy
  $('lineup').disabled = busy || !notes.some(x => x.project)
  $('copy').title = 'Copy all notes, with their pictures'
  $('lineup').hidden = !lineup
  $('lineup').title = n && $('lineup').disabled ? 'Lineup needs a page of a project that runs on this Mac' : 'Add the notes to Lineup as a task'
  $('clear').disabled = !n || busy
  $('end').title = `Stop noting (Escape${keys ? ' or ' + keys : ''}). Notes are kept`
  if (!$('list').hidden) renderList()
  arrange()
}

/** Moves a panel. Positions are in the page's pixels, which the browser's zoom makes bigger. */
const at = (el, x, y) => { el.style.transform = `translate(${x / scale}px, ${y / scale}px)` }
const view = () => sight ?? { x: 0, y: 0, w: innerWidth, h: innerHeight }
const fitX = (x, w) => { const v = view(), edge = 8 * scale; return Math.max(v.x + edge, Math.min(v.x + v.w - w - edge, x)) }
const fitY = (y, h, low = view().y + view().h) => { const edge = 8 * scale; return Math.max(view().y + edge, Math.min(low - h - edge, y)) }
const sizeOf = el => el.getBoundingClientRect()

let place = null            // where the bar was moved to, as a part of the window
function arrange() {
  const bar = $('bar'), b = sizeOf(bar), gap = 8 * scale, v = view()
  const x = fitX(v.x + v.w * (place?.x ?? .5) - b.width / 2, b.width), y = fitY(place ? v.y + v.h * place.y - b.height / 2 : v.y + v.h - b.height - 18 * scale, b.height)
  const low = y > v.y + v.h / 2
  at(bar, x, y)
  let edge = low ? y - gap : y + b.height + gap
  for (const id of ['message', 'list']) {
    const el = $(id)
    if (el.hidden) continue
    const r = sizeOf(el), left = id === 'list' && !$('count').hidden ? sizeOf($('count')).left - 10 * scale : x + (b.width - r.width) / 2
    at(el, fitX(left, r.width), low ? edge - r.height : edge)
    edge += (low ? -1 : 1) * (r.height + gap)
  }
  sendMode()
}
const uiRects = () => dragging ? [{ x: 0, y: 0, w: innerWidth, h: innerHeight }] : ['bar', 'list', 'message'].map($).filter(e => !e.hidden).map(sizeOf).map(r => ({ x: r.x - 2, y: r.y - 2, w: r.width + 4, h: r.height + 4 }))
let sentMode = ''
function sendMode(more) {
  const m = { t: 'mode', mode, rects: mode === 'use' ? uiRects() : [], ...more }, s = JSON.stringify(m)
  if (!port || s === sentMode) return
  sentMode = s
  port.postMessage(m)
}

let dragging = null
$('grip').onpointerdown = e => {
  const b = sizeOf($('bar'))
  dragging = { x: e.clientX - b.x - b.width / 2, y: e.clientY - b.y - b.height / 2 }
  $('grip').setPointerCapture(e.pointerId)
  arrange()
}
$('grip').onpointermove = e => {
  if (!dragging) return
  const v = view()
  place = { x: (e.clientX - dragging.x - v.x) / v.w, y: (e.clientY - dragging.y - v.y) / v.h }
  arrange()
}
$('grip').onpointerup = () => { dragging = null; arrange(); chrome.storage.local.set({ bar: place }) }

// ---- Messages

let messageEnds = 0
/** kind: done, warn, bad, busy or plain. Good news goes away by itself. */
function say(kind, title, more = '', answers = []) {
  clearTimeout(messageEnds)
  const m = $('message')
  m.className = 'panel ' + kind
  m.querySelector('use').setAttribute('href', '#i-' + ({ done: 'check', warn: 'alert', bad: 'alert', busy: 'wait' }[kind] ?? 'queue'))
  m.querySelector('svg').toggleAttribute('hidden', kind === 'plain')
  m.querySelector('b').textContent = title
  m.querySelector('div span').textContent = more
  m.querySelector('.answers').replaceChildren(...answers.map(([words, act, main]) => { const b = make('button', main ? 'main' : 'soft', words); b.onclick = act; return b }))
  m.hidden = false
  if (kind === 'done' || kind === 'plain') messageEnds = setTimeout(hush, kind === 'plain' ? 9000 : 7000)
  arrange()
}
function hush() { clearTimeout(messageEnds); if ($('message').hidden) return; $('message').hidden = true; keep(); arrange() }
$('hide').onclick = hush

/** The keyboard goes back to where Escape and the arrow keys work. */
function keep() { if (!box && document.activeElement?.closest('[hidden]')) document.activeElement.blur() }

// ---- The list

const nameOf = s => s.covers ? 'Area in ' + (s.parts?.[0] ?? s.label) : s.parts?.[0] ? `${s.parts[0]}, ${s.label}` : s.label
const short = url => { const u = new URL(url); return u.protocol === 'file:' ? decodeURIComponent(u.pathname.split('/').slice(-2).join('/')) : u.host + (u.pathname === '/' ? '' : u.pathname) + u.search + u.hash }

function renderList() {
  const groups = new Map(), focused = document.activeElement?.closest('.row')?.dataset.id
  notes.forEach((n, i) => groups.set(n.page.url, [...groups.get(n.page.url) ?? [], { ...n, n: i + 1 }]))
  const out = []
  for (const [url, list] of groups) {
    const h = make('h2')
    h.append(make('b', '', list[0].page.title || short(url)), make('span', '', url === page?.url ? 'This page' : short(url)))
    h.title = url
    out.push(h)
    for (const n of list) {
      const row = make('div', 'row'), open = make('button', 'open'), words = make('span'), bin = make('button', 'icon')
      const lost = url === page?.url && foundIds && !foundIds.includes(n.id)
      words.append(make('b', '', n.text), make('small', '', (lost ? 'Not on the page now, ' : '') + nameOf(n.spot)))
      open.append(make('span', 'number', n.n), words)
      open.title = url === page?.url ? 'Show and edit' : 'Go to that page'
      open.onclick = () => openNote(n)
      bin.append(icon('close'))
      bin.title = 'Remove'
      bin.ariaLabel = `Remove note ${n.n}`
      bin.onclick = () => remove([n.id])
      row.dataset.id = n.id
      row.append(open, bin)
      row.onpointerenter = () => port.postMessage({ t: 'show', id: n.id })
      row.onpointerleave = () => port.postMessage({ t: 'show' })
      out.push(row)
    }
  }
  $('list').replaceChildren(...out)
  if (focused) $('list').querySelector(`[data-id="${focused}"] .open`)?.focus()
}
function showList(on) {
  $('list').hidden = !on || !notes.length
  $('count').ariaExpanded = String(!$('list').hidden)
  if (!$('list').hidden) renderList()
  else port.postMessage({ t: 'show' })
  arrange()
}
$('count').onclick = () => { leaveBox(); showList($('list').hidden) }
$('list').onkeydown = e => {
  const rows = [...document.querySelectorAll('.row .open')], i = rows.findIndex(r => r.parentNode.contains(document.activeElement))
  if (e.key === 'ArrowDown' || e.key === 'ArrowUp') { rows[Math.max(0, Math.min(rows.length - 1, i + (e.key === 'ArrowDown' ? 1 : -1)))]?.focus(); e.preventDefault(); e.stopPropagation() }
  if ((e.key === 'Backspace' || e.key === 'Delete') && i >= 0) { remove([rows[i].parentNode.dataset.id]); (rows[i + 1] ?? rows[i - 1])?.focus(); e.preventDefault() }
}

async function openNote(n) {
  if (n.page.url !== page?.url) {
    await chrome.storage.session.set({ open: { id: n.id, tab } })
    return ask('go', { url: n.page.url })
  }
  showList(false)
  if (mode === 'use') await setMode('note')
  port.postMessage({ t: 'edit', id: n.id })
}

async function remove(ids) {
  const words = ids.length === 1 ? `Removed note ${numberOf(ids[0])}` : `Cleared ${plural(ids.length, 'note')}`
  await ask('remove', { ids })
  say('plain', words, '', [['Undo', async () => { await ask('undo'); hush() }]])
}
$('clear').onclick = async () => { leaveBox(); showList(false); await allIn(); remove(notes.map(n => n.id)) }

// ---- Using the page, and going back to noting

async function setMode(to) {
  if (to === mode) return
  mode = to
  if (mode === 'use') { leaveBox(); letGo(); showList(false) }
  await ask('mode', { mode })
  render()
  if (mode === 'use') { say('plain', 'The page works as usual', `Open a menu or point at something, then press ${keys || 'the shortcut'} to note it`); sendMode({ back: true }) } else hush()
}
$('use').onclick = () => setMode(mode === 'use' ? 'note' : 'use')
$('end').onclick = () => ask('stop')
$('still').onclick = () => { letGo(); $('still').blur() }
function letGo() {
  if (!still) return
  still.image.close()
  still = null
  port.postMessage({ t: 'release' })
  render()
}

// ---- Picking a spot

const pad = $('catch')
let down = null, pending = null
const point = e => ({ x: e.clientX, y: e.clientY })
pad.onpointermove = e => {
  if (box || busy || picking) return
  if (down) {
    const x = Math.min(down.x, e.clientX), y = Math.min(down.y, e.clientY), w = Math.abs(e.clientX - down.x), h = Math.abs(e.clientY - down.y)
    if (down.area || w > 5 * scale || h > 5 * scale) {
      if (!down.area) port.postMessage({ t: 'move' })
      down.area = { x, y, w, h }
      $('drag').hidden = false
      Object.assign($('drag').style, { transform: `translate(${x}px, ${y}px)`, width: w + 'px', height: h + 'px' })
    }
    return
  }
  if (!pending) requestAnimationFrame(() => { if (pending && !box) port.postMessage({ t: 'move', ...pending }); pending = null })
  pending = point(e)
}
pad.onpointerleave = () => { pending = null; if (!down) port?.postMessage({ t: 'move' }) }
pad.onpointerdown = e => {
  if (e.button !== 0) return
  e.preventDefault()
  showList(false)
  if (box) return leaveBox()
  if (busy || picking || !port) return
  hush()
  down = point(e)
  pad.setPointerCapture(e.pointerId)
}
pad.onpointerup = e => {
  if (!down) return
  const { area } = down, p = { x: down.x, y: down.y }
  down = null
  $('drag').hidden = true
  waitForPick()
  port.postMessage(area && area.w > 3 && area.h > 3 ? { t: 'area', area } : { t: 'pick', ...p })
}
pad.onpointercancel = () => { down = null; $('drag').hidden = true }
/** Until the picture is taken, further clicks do nothing. */
let late = 0
function waitForPick() { picking = true; clearTimeout(late); late = setTimeout(picks, 4000) }
function picks() { clearTimeout(late); picking = false }
addEventListener('contextmenu', e => { if (!e.target.closest('textarea')) e.preventDefault() })

addEventListener('wheel', e => {
  if (e.target.closest('.panel')) return
  e.preventDefault()
  if (box || !port || e.ctrlKey) return
  const k = e.deltaMode === 1 ? 16 : e.deltaMode === 2 ? innerHeight : 1
  scrollPage(e.clientX, e.clientY, e.deltaX * k, e.deltaY * k)
}, { passive: false })
function scrollPage(x, y, dx, dy) {
  letGo()
  port.postMessage({ t: 'scroll', x, y, dx, dy })
}

const decode = async shot => ({ image: await createImageBitmap(fromBase64(shot.data.split(',')[1], 'image/png')), cover: shot.cover })

async function picked({ spot, still: held, page: now, sight: seen }) {
  page = { ...page, ...now }
  let shot = null, parts = {}
  if (held && still) { shot = still; parts = still.parts }
  else {
    try {
      const r = await ask('capture', { paths: spot.near })
      parts = r.parts
      if (r.shot) shot = await decode(r.shot)
    } catch {}
    port.postMessage({ t: 'quiet', on: false })
  }
  picks()
  // The note's number on the page would be in the way of what it is about, so it only comes when it is saved.
  openBox({ spot, shot, parts, sight: seen }, '')
}

// ---- The note box

function showWhat() {
  const s = box.spot, parts = s.parts ?? box.parts?.[s.near?.[0]]?.parts ?? []
  $('what').firstChild.textContent = s.covers ? 'Area' : parts[0] ?? ''
  $('what').lastChild.textContent = (s.covers ? 'in ' : '') + s.label
  $('what').title = [parts.join(' < '), s.label].filter(Boolean).join('\n')
}
function openBox(b, text) {
  box = b
  const words = $('note').querySelector('textarea')
  words.value = text
  $('note').querySelector('.number').textContent = b.id ? numberOf(b.id) : notes.length + 1
  $('steps').hidden = !!b.id || !!b.spot.covers
  $('delete').hidden = !b.id
  $('cancel').hidden = !!b.id
  const lack = !b.id && !b.shot
  $('lack').hidden = !lack
  $('lack').lastChild.textContent = lack ? `No picture. Press ${keys || 'the shortcut'} to allow them here` : ''
  $('note').hidden = false
  pad.classList.add('off')
  showWhat()
  putBox(b.rect ?? b.spot.rect)
  words.focus()
  words.setSelectionRange(text.length, text.length)
}
/** Next to the spot, without hiding it if there is room. */
function putBox(r) {
  const n = sizeOf($('note')), g = 12 * scale, bar = sizeOf($('bar')), v = view(), right = v.x + v.w, bottom = v.y + v.h
  if (!r) return at($('note'), v.x + (v.w - n.width) / 2, v.y + (v.h - n.height) / 2)
  const low = bar.y > v.y + v.h / 2 ? bar.y : bottom, x = fitX(r.x, n.width)
  if (r.y + r.h + g + n.height < low) return at($('note'), x, Math.max(v.y + g, r.y + r.h + g))
  if (r.y - g - n.height > v.y + 8) return at($('note'), x, Math.min(low, r.y) - g - n.height)
  const y = fitY(r.y, n.height, low)
  if (r.x + r.w + g + n.width < right) return at($('note'), r.x + r.w + g, y)
  if (r.x - g - n.width > v.x + 8) return at($('note'), r.x - g - n.width, y)
  at($('note'), right - n.width - g, low - n.height - g)
}
/** keepShot: the picture is still needed, and whoever took it closes it. */
function closeBox(id, keepShot) {
  if (!box) return
  if (box.shot && !keepShot && box.shot !== still) box.shot.image.close()
  box = null
  $('note').hidden = true
  pad.classList.remove('off')
  document.activeElement?.blur()
  port.postMessage({ t: 'done', id })
}
/** A click beside the box saves what was typed, so nothing is lost. */
function leaveBox() { if ($('note').querySelector('textarea').value.trim()) save(); else closeBox() }

let saving = Promise.resolve()
/** Several notes can be on their way at once. */
const save = () => { saving = Promise.all([saving, saveBox().catch(e => say('bad', 'The note wasn\'t saved', e.message))]) }
/** Waits until everything that was typed is stored and its project is known. */
async function allIn() {
  await saving
  await ask('settled')
  notes = (await chrome.storage.local.get('notes')).notes ?? []
}
async function saveBox() {
  const text = $('note').querySelector('textarea').value.trim(), b = box
  if (!b) return
  if (!text) return closeBox()
  if (b.id) { closeBox(); return ask('change', { id: b.id, more: { text } }) }
  const { near, rect, ...spot } = b.spot, about = b.parts?.[near[0]] ?? {}, id = crypto.randomUUID(), here = page
  closeBox(id, true)
  const picture = b.shot ? await cut(b.shot.image, rect, { ...b.sight, ratio: b.shot.image.width / b.sight.w }, b.shot.cover).catch(() => null) : null
  if (b.shot && b.shot !== still) b.shot.image.close()
  const note = { id, text, page: { ...here, zoom: Math.round(zoom * 100) / 100 }, spot: { ...spot, rect, ...about, tag: spot.label.split(/[#.]/)[0] }, project: null }
  await ask('add', { note, picture })
}
const step = up => { if (box && !box.id && !box.spot.covers) port.postMessage({ t: 'step', up }) }
async function stepped({ spot }) {
  if (!box) return
  box.spot = spot
  if (!box.parts?.[spot.near[0]] && box.shot !== still) box.parts = { ...box.parts, ...await ask('parts', { paths: spot.near }).catch(() => ({})) }
  if (box) showWhat()
}
$('wider').onclick = () => { step(true); $('note').querySelector('textarea').focus() }
$('narrower').onclick = () => { step(false); $('note').querySelector('textarea').focus() }
$('cancel').onclick = () => closeBox()
$('delete').onclick = () => { const { id } = box; closeBox(); remove([id]) }
$('note').onsubmit = e => { e.preventDefault(); save() }
$('note').querySelector('textarea').onkeydown = e => {
  if (e.isComposing) return
  if (e.key === 'Enter' && !e.shiftKey) { e.preventDefault(); save() }
  if ((e.key === 'ArrowUp' || e.key === 'ArrowDown') && !e.target.value) { e.preventDefault(); step(e.key === 'ArrowUp') }
}

addEventListener('keydown', e => {
  if (e.isComposing) return
  if (e.key === 'Escape') {
    e.preventDefault()
    if (box) closeBox()
    else if (!$('list').hidden) { showList(false); keep() }
    else if (!$('message').hidden && $('message').querySelector('.answers button')) hush()
    else ask('stop')
    return
  }
  if (box || mode === 'use' || e.metaKey || e.ctrlKey || e.altKey || document.activeElement !== document.body) return
  const far = innerHeight * .9, by = { ArrowDown: [0, 60], ArrowUp: [0, -60], ArrowRight: [60, 0], ArrowLeft: [-60, 0], PageDown: [0, far], PageUp: [0, -far], ' ': [0, e.shiftKey ? -far : far], Home: [0, -1e7], End: [0, 1e7] }[e.key]
  if (by) { e.preventDefault(); scrollPage(innerWidth / 2, innerHeight / 2, ...by) }
})

// ---- Handing over

/** Saves the pictures and the text. Without the helper, the text alone is still good to copy. */
async function prepare(list) {
  const all = notes.map((n, i) => ({ ...n, n: i + 1 })).filter(n => list.includes(n.id))
  const kept = await ask('pictures', { ids: list }), drawn = [], pictures = []
  for (const n of all) if (kept[n.id]) { pictures.push({ name: `${n.n}.webp`, data: await drawMark(kept[n.id], n.n) }); drawn.push(n.id) }
  const folder = '@@' + crypto.randomUUID()
  const saved = await ask('helper', { message: { op: 'save', text: notesText(all, { folder, drawn }), mark: folder, pictures } })
  return saved.ok ? { ...saved, text: notesText(all, { folder: saved.folder, drawn }), drawn: drawn.length } : { ...saved, text: notesText(all) }
}
function toClipboard(text) {
  const t = document.createElement('textarea')
  t.value = text
  t.style.position = 'fixed'
  t.style.opacity = 0
  document.body.append(t)
  t.select()
  const ok = document.execCommand('copy')
  t.remove()
  return ok
}

$('copy').onclick = async () => {
  leaveBox()
  showList(false)
  busy = true
  render()
  say('busy', 'Getting the notes ready')
  let r
  try { await allIn(); r = await prepare(notes.map(x => x.id)) } catch (e) { busy = false; render(); return say('bad', 'The notes couldn\'t be put together', e.message) }
  busy = false
  render()
  const n = notes.length
  const copy = () => {
    if (!toClipboard(r.text)) return say('warn', 'The notes are ready', 'Chrome wants one more click to copy them', [['Copy', copy, true]])
    if (r.ok) return say('done', `Copied ${plural(n, 'note')}, paste ${n === 1 ? 'it' : 'them'} into Claude`, r.drawn < n ? `${plural(n - r.drawn, 'note')} without a picture` : '', [['Clear notes', () => $('clear').click()]])
    say('warn', `Copied ${plural(n, 'note')} without pictures`, r.missing ? 'For pictures, run ./setup.sh in the pinpoint folder once' : r.error, r.missing ? [['How', () => ask('setup')]] : [])
  }
  copy()
}

$('lineup').onclick = async () => {
  leaveBox()
  showList(false)
  await allIn()
  const known = notes.filter(n => n.project), folders = [...new Set(known.map(n => n.project.folder))], left = notes.length - known.length
  const names = folders.map(f => f.split('/').pop()).join(', ')
  const add = async program => {
    chrome.storage.local.set({ program })
    busy = true
    render()
    say('busy', 'Adding to Lineup')
    const states = []
    let error = ''
    try {
      for (const f of folders) {
        const list = known.filter(n => n.project.folder === f), saved = await prepare(list.map(n => n.id))
        const r = saved.ok ? await ask('helper', { message: { op: 'lineup', set: saved.folder, project: f, with: program, title: titleFor(list) } }) : saved
        if (!r.ok) { error = r.error; break }
        states.push(r.state)
      }
    } catch (e) { error = e.message }
    busy = false
    render()
    const name = program === 'claude' ? 'Claude' : 'Codex', rest = left ? `${plural(left, 'note')} left out, not from a project on this Mac` : ''
    if (error) return say('bad', 'Lineup didn\'t take it', states.length ? `${error}. ${states.length} of ${folders.length} projects were added` : error)
    if (states.includes('needs-folder')) return say('warn', 'Allow the folder in Lineup first', `The task is saved there and starts once ${names} is allowed`)
    say('done', `Added to Lineup for ${name}`, rest || names, [['Clear notes', () => $('clear').click()]])
  }
  const { program = 'claude' } = await chrome.storage.local.get('program')
  say('ask', `Add ${plural(known.length, 'note')} to Lineup`, names, [['Claude', () => add('claude'), program !== 'codex'], ['Codex', () => add('codex'), program === 'codex']])
  $('message').querySelector('.main').focus()
}
$('message').onkeydown = e => {
  if (e.key !== 'ArrowLeft' && e.key !== 'ArrowRight') return
  const all = [...$('message').querySelectorAll('.answers button')], i = all.indexOf(document.activeElement)
  all[i + (e.key === 'ArrowRight' ? 1 : -1)]?.focus()
  e.stopPropagation()
}

// ---- Starting

async function refresh() {
  notes = (await chrome.storage.local.get('notes')).notes ?? []
  if (!notes.length) $('list').hidden = true
  sendPins()
  render()
}
function sendPins() {
  port.postMessage({ t: 'pins', list: mine().map(n => ({ id: n.id, n: numberOf(n.id), selector: n.spot.selector, tag: n.spot.tag, box: n.spot.box })) })
}
/** Keeps the interface the same size, whatever the browser's zoom or a pinch does to the page. */
function setScale() {
  scale = (sight ? sight.w / page.w : 1) / zoom
  root.style.setProperty('--s', scale)
  port.postMessage({ t: 'zoom', scale })
  render()
}

/** Takes over the picture of the page held still, or goes on without one. */
async function begin() {
  const h = await ask('held').catch(() => null)
  mode = (await ask('hello')).mode ?? 'note'
  still?.image.close()
  still = null
  let picture = null
  if (h) {
    picture = fromBase64(h.data.split(',')[1], 'image/png')
    still = { image: await createImageBitmap(picture), cover: h.cover, parts: h.parts }
  }
  $('bar').hidden = false
  hush()
  render()
  sentMode = ''
  port.postMessage({ t: 'ready', mode, scale, picture, rects: uiRects() })
}

const hears = {
  over({ pin }) { pad.classList.toggle('pin', !!pin); pad.title = '' },
  picked,
  stepped,
  edit({ id, rect }) { picks(); const n = notes.find(x => x.id === id); if (n) openBox({ id, spot: n.spot, rect: rect ?? null }, n.text); if (n && !rect) putBox(null) },
  rect({ rect }) { if (box && box.resized) putBox(rect) },
  page(m) {
    const moved = page && m.page.url !== page.url
    page = m.page
    // Both widths are the page's. This frame's own can be the old one for a moment after the window changes size.
    const s = m.sight.w < page.w - 1 ? m.sight : null
    if (JSON.stringify(s) !== JSON.stringify(sight)) { sight = s; setScale() }
    foundIds = null
    if (moved) letGo()
    sendPins()
    render()
    openWanted()
  },
  found({ ids }) { foundIds = ids; if (!$('list').hidden) renderList() },
  held() { if (still) { still.matters = true; render() } },
  loose: () => { if (!box) letGo() },
  again: () => begin().catch(() => {})
}
/** After going to another page from the list, its note opens by itself. */
async function openWanted() {
  const { open } = await chrome.storage.session.get('open')
  if (!open || open.tab !== tab) return
  const n = mine().find(x => x.id === open.id)
  if (!n) return
  await chrome.storage.session.remove('open')
  setTimeout(() => port.postMessage({ t: 'show', id: n.id }), 400)
}

async function connect(p) {
  port = p
  port.onmessage = e => hears[e.data.t]?.(e.data)
  const [{ bar }, { zoom: z, keys: k, id }] = await Promise.all([chrome.storage.local.get('bar'), ask('hello')])
  place = bar ?? null
  keys = k
  tab = id
  zoom = z
  setScale()
  notes = (await chrome.storage.local.get('notes')).notes ?? []
  await begin()
  chrome.storage.local.onChanged.addListener(c => { if (c.notes) refresh() })
  chrome.runtime.onMessage.addListener((m, s, answer) => {
    if (s.id !== chrome.runtime.id || m.tab !== tab) return
    if (m.t === 'zoom') { zoom = m.zoom; setScale() }
    // Ending in the middle of a note, or right after one, keeps the note.
    if (m.t === 'ending') { if (box && $('note').querySelector('textarea').value.trim()) save(); saving.then(() => answer(true), () => answer(true)); return true }
  })
  const h = await ask('helper', { message: { op: 'hello' } })
  lineup = !!h.lineup
  render()
}
addEventListener('resize', () => { if (still) letGo(); if (box) { box.resized = true; clearTimeout(box.settle); const b = box; b.settle = setTimeout(() => { b.resized = false }, 400) } render() })

// The page can't know this secret, so nothing it sends is taken.
addEventListener('message', async e => {
  if (e.source !== parent || !e.ports[0] || port) return
  const { token } = await ask('hello')
  if (token && e.data?.token === token && !port) connect(e.ports[0])
})

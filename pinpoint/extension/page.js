// The part inside the page: finds what is under the pointer and draws outlines and pins.
// Everything that is typed or clicked goes to frame.html, a frame of the extension, so the page never sees it.
(() => {
  if (globalThis.pinpointPage) return
  const F = PinpointFind
  const inkOf = { hover: '#4aa3ff', note: '#ff9f2e' }

  let host, layer, still, frame, port, outline, tag
  let mode = 'note', quiet = false, open = false, ready = false, uiRects = [], zoom = 1
  let seen = null              // what was in view when the page was held still: element to { rect, looks, path, parent }
  let hovered = null           // how the elements under the pointer looked then
  let selected = null          // { el, area, trail, x, y }
  let pointed = null           // element under the pointer
  let pins = [], bound = new Map(), shown = null, lastFound = ''
  let before = null            // what had the keyboard before Pinpoint took it
  let stolen = 0, times = 0, ticks = 0, heldFor = 0, lastKey = '', lastRect = ''

  // ---- Elements, through shadow roots and frames of the same site

  const shadow = el => { try { return el.shadowRoot ?? chrome.dom.openOrClosedShadowRoot(el) } catch { return null } }
  const inner = el => { if (el.localName !== 'iframe') return null; try { return el.contentDocument } catch { return null } }
  const frameOf = doc => { try { return doc?.defaultView?.frameElement ?? null } catch { return null } }
  const above = el => el.parentElement ?? el.getRootNode().host ?? (el === el.ownerDocument.documentElement ? frameOf(el.ownerDocument) : null) ?? seen?.get(el)?.parent ?? null

  /** Where a frame's content starts and how much it is scaled, in the page's coordinates. */
  function offset(doc) {
    const f = frameOf(doc)
    if (!f) return { x: 0, y: 0, k: 1 }
    const o = offset(f.ownerDocument), r = f.getBoundingClientRect(), s = f.ownerDocument.defaultView.getComputedStyle(f), k = f.offsetWidth ? r.width / f.offsetWidth : 1
    return { x: o.x + (r.left + (f.clientLeft + parseFloat(s.paddingLeft)) * k) * o.k, y: o.y + (r.top + (f.clientTop + parseFloat(s.paddingTop)) * k) * o.k, k: o.k * k }
  }
  function liveRect(el) {
    const r = el.getBoundingClientRect(), o = offset(el.ownerDocument)
    return { x: o.x + r.left * o.k, y: o.y + r.top * o.k, w: r.width * o.k, h: r.height * o.k }
  }
  const rectOf = el => seen?.get(el)?.rect ?? liveRect(el)
  const holds = (r, x, y) => x >= r.x && y >= r.y && x < r.x + r.w && y < r.y + r.h
  const sameRect = (a, b) => ['x', 'y', 'w', 'h'].every(k => Math.abs(a[k] - b[k]) < 1.5)

  function live(x, y) {
    let root = document, found = null
    for (let i = 0; i < 20; i++) {
      const el = root.elementsFromPoint(x, y).find(e => e !== host && e.getRootNode() === root)
      if (!el || el === found) break
      found = el
      const doc = inner(el), next = doc ?? shadow(el)
      if (!next) break
      if (doc) { const o = offset(doc), p = offset(el.ownerDocument); x = (x * p.k + p.x - o.x) / o.k; y = (y * p.k + p.y - o.y) / o.k }
      root = next
    }
    return found
  }
  /** It was there when the page was held still, but isn't any more: a menu that closed, a tooltip. */
  function gone(el) {
    if (!el.isConnected || !el.checkVisibility({ opacityProperty: true, visibilityProperty: true })) return true
    const a = seen.get(el).rect, b = liveRect(el)
    return b.x > a.x + a.w || b.y > a.y + a.h || b.x + b.w < a.x || b.y + b.h < a.y
  }
  function hit(x, y) {
    let el = null
    if (seen) for (const [e, s] of [...seen].reverse()) if (holds(s.rect, x, y) && gone(e)) { el = e; break }
    el ??= live(x, y)
    while (seen && el && !seen.has(el)) el = above(el)
    el ??= document.documentElement
    // An icon counts as one thing, not as its lines.
    for (let svg = el.ownerSVGElement; svg; svg = svg.ownerSVGElement) { const r = rectOf(svg); if (r.w <= 64 && r.h <= 64) el = svg }
    return el
  }

  /** The way to an element from the top, which the page's own side can follow too. */
  function pathOf(el) {
    let path = ''
    for (let at = el; ;) {
      const p = at.parentElement
      if (p) { path = `/${[...p.children].indexOf(at)}${path}`; at = p; continue }
      const root = at.getRootNode(), f = root.nodeType === 9 && frameOf(root)
      if (root.host) { path = `/s/${[...root.children].indexOf(at)}${path}`; at = root.host } else if (f) { path = `/f${path}`; at = f } else return path
    }
  }

  /** Notes everything in view, before anything can close or lose its hover look. */
  function hold() {
    seen = null
    const found = new Map(), behind = new Map()
    let left = 60000
    const visit = (el, path, parent) => {
      if (left-- < 0 || el === host) return
      const rect = liveRect(el)
      if (rect.w && rect.h && rect.x < innerWidth && rect.y < innerHeight && rect.x + rect.w > 0 && rect.y + rect.h > 0
        && found.size < 8000 && el.checkVisibility({ opacityProperty: true, visibilityProperty: true })) found.set(el, { rect, looks: F.looks(el, behind), path, parent })
      const s = shadow(el), doc = inner(el)?.documentElement
      if (s) [...s.children].forEach((c, i) => visit(c, `${path}/s/${i}`, el))
      if (doc) visit(doc, path + '/f', el);
      [...el.children].forEach((c, i) => visit(c, `${path}/${i}`, el))
    }
    visit(document.documentElement, '', null)
    hovered = new Map([...lively()].map(el => [el, looksNow(el)]))
    seen = found
    heldFor = 0
    bound.clear()
  }
  /** Elements that react to the pointer or the keyboard, with everything that usually changes. */
  function lively() {
    const all = [...document.querySelectorAll(':hover')].filter(e => e !== document.documentElement && e !== document.body), small = all.find(e => e.getElementsByTagName('*').length < 300), a = document.activeElement
    return new Set([...all, ...small?.getElementsByTagName('*') ?? [], ...a && a !== document.body && a !== host ? [a] : []])
  }
  const looksNow = el => ['', '::before', '::after'].map(p => {
    const s = getComputedStyle(el, p || undefined)
    return p && s.content === 'none' ? '' : [s.content, s.opacity, s.visibility, s.display, s.color, s.backgroundColor, s.backgroundImage, s.borderColor, s.outline, s.boxShadow, s.transform, s.filter, s.textDecoration].join()
  }).join()
  /** True once something closed or lost its hover look, so the page has to stay held still. */
  const changed = () => [...seen.keys()].some(gone) || [...hovered].some(([el, looks]) => looksNow(el) !== looks)

  function release() {
    if (!seen) return
    seen = hovered = null
    still.hidden = true
    pointed = null
  }

  // ---- What a note says about its spot

  function selectors(el) {
    const out = []
    for (let at = el; at;) {
      const root = at.getRootNode()
      if (root.nodeType === 9 || root.host) { out.unshift(F.selector(at, root)); at = root.host ?? frameOf(root); continue }
      // It was removed, so start from where it used to be.
      const top = root.nodeType === 1 ? root : at, parent = seen?.get(top)?.parent
      const short = F.selector(top, { querySelectorAll: () => [top] }) + (at === top ? '' : ' ' + F.selector(at, top))
      if (!parent) { out.unshift(short); break }
      const up = selectors(parent)
      out.unshift(...up.slice(0, -1), `${up.at(-1)} > ${short}`)
      break
    }
    return out
  }
  function describe(el) {
    const s = seen?.get(el), rect = rectOf(el), near = []
    for (let up = el; up && near.length < 12; up = above(up)) near.push(seen?.get(up)?.path ?? pathOf(up))
    return {
      near, rect, selector: selectors(el), label: F.label(el).slice(0, 160), text: F.text(el), role: (el.getAttribute('role') || '').slice(0, 30),
      at: { x: rect.x + scrollX, y: rect.y + scrollY }, looks: s?.looks ?? F.looks(el), field: F.isField(el)
    }
  }
  function describeArea(area) {
    let el = hit(area.x + area.w / 2, area.y + area.h / 2)
    const around = e => { const r = rectOf(e); return r.x <= area.x + 1 && r.y <= area.y + 1 && r.x + r.w >= area.x + area.w - 1 && r.y + r.h >= area.y + area.h - 1 }
    while (above(el) && !around(el)) el = above(el)
    selected = { el, area, trail: [] }
    const touches = e => { const r = rectOf(e); return r.w && r.h && r.x < area.x + area.w && r.y < area.y + area.h && r.x + r.w > area.x && r.y + r.h > area.y }
    let inside = [...el.children].filter(touches)
    while (inside.length === 1 && inside[0].children.length) inside = [...inside[0].children].filter(touches)
    const covers = inside.slice(0, 4).map(e => ({ label: F.label(e, 2).slice(0, 80), text: F.text(e, 30) }))
    const r = rectOf(el)
    return { ...describe(el), rect: area, at: { x: area.x + scrollX, y: area.y + scrollY }, covers, box: { x: area.x - r.x, y: area.y - r.y, w: area.w, h: area.h } }
  }

  function pageInfo() {
    const u = new URL(location.href)
    u.username = u.password = ''
    // Addresses can carry logins. Those stay out of the notes.
    for (const k of [...u.searchParams.keys()]) if (/token|secret|passw|apikey|(^|[_-])(pwd|key|code|sig|signature|auth|session|sid|jwt|otp)($|[_-])/i.test(k)) u.searchParams.set(k, 'hidden')
    if (!/^#(\/|!)/.test(u.hash) || /token|secret|passw/i.test(u.hash)) u.hash = ''
    let dark = false
    for (const el of [document.body, document.documentElement]) {
      const m = el && /^rgba?\((\d+), (\d+), (\d+)(?:, ([\d.]+))?\)/.exec(getComputedStyle(el).backgroundColor)
      if (m && m[4] !== '0') { dark = m[1] * .3 + m[2] * .59 + m[3] * .11 < 110; break }
      if (el === document.documentElement) dark = /dark/.test(getComputedStyle(el).colorScheme) && (matchMedia('(prefers-color-scheme: dark)').matches || !/light/.test(getComputedStyle(el).colorScheme))
    }
    return { url: u.href.slice(0, 500), title: document.title.slice(0, 200), w: innerWidth, h: innerHeight, dark }
  }
  /** The part of the window that can be seen, which is smaller after a pinch on the trackpad. Pictures show only that. */
  function inSight() {
    const v = visualViewport
    return v.scale > 1.01 ? { x: v.offsetLeft, y: v.offsetTop, w: innerWidth / v.scale, h: innerHeight / v.scale } : { x: 0, y: 0, w: innerWidth, h: innerHeight }
  }

  // ---- Drawing

  const make = (kind, parent) => { const d = document.createElement('div'); d.className = kind; parent.append(d); return d }
  /** k undoes the browser's zoom for things that keep their size. */
  function place(d, r, grow = 0, k = 1) {
    d.style.transform = `translate(${(r.x - grow) * k}px, ${(r.y - grow) * k}px)`
    if (r.w !== undefined) { d.style.width = r.w + grow * 2 + 'px'; d.style.height = r.h + grow * 2 + 'px' }
  }
  function draw() {
    const el = mode === 'note' && !selected && !shown && pointed, target = selected ? selected.area ?? rectOf(selected.el) : shown ? pinRect(shown) : el && rectOf(el)
    outline.hidden = tag.hidden = !target
    if (!target) return
    outline.classList.toggle('noted', !!(selected || shown))
    place(outline, target, 2 / zoom)
    const words = el ? `${F.label(el, 2)}\n${Math.round(target.w)} x ${Math.round(target.h)}` : ''
    tag.hidden = !el
    if (!el) return
    if (tag.dataset.words !== words) {
      tag.dataset.words = words
      const [name, size] = words.split('\n')
      tag.firstChild.textContent = name.length > 48 ? name.slice(0, 47) + '…' : name
      tag.lastChild.textContent = size
    }
    const { width: w, height: h } = tag.getBoundingClientRect(), gap = 6
    const y = target.y - h - gap >= 4 ? target.y - h - gap : target.y + target.h + h + gap < innerHeight ? target.y + target.h + gap : Math.max(4, target.y + gap)
    place(tag, { x: Math.max(4, Math.min(innerWidth - w - 4, target.x - 2)), y }, 0, zoom)
  }

  function find(pin) {
    const kept = bound.get(pin.id)
    if (kept && (seen ? seen.has(kept) : kept.isConnected)) return kept
    let root = document, el = null
    for (const s of pin.selector) {
      if (!root) return null
      try { el = root.querySelector(s) } catch { return null }
      if (!el) return null
      root = inner(el) ?? shadow(el)
    }
    if (el && pin.tag !== el.localName) el = null
    if (el) bound.set(pin.id, el)
    return el
  }
  function pinRect(pin) {
    if (!pin.el) return null
    const r = rectOf(pin.el)
    return pin.box ? { x: r.x + pin.box.x, y: r.y + pin.box.y, w: pin.box.w, h: pin.box.h } : r
  }
  /** Boxes that scroll or cut off their content, so a pin goes away with its element. */
  function clips(el) {
    const out = []
    let fixed = false
    for (let up = el; up; up = above(up)) {
      const s = up.ownerDocument.defaultView.getComputedStyle(up)
      if (up !== el && !fixed && up !== document.documentElement && up !== document.body && /auto|scroll|hidden|clip/.test(s.overflow + s.overflowX + s.overflowY)) out.push(up)
      fixed ||= s.position === 'fixed'
    }
    return out
  }
  function drawPins() {
    const used = []
    for (const p of pins) {
      const r = pinRect(p)
      let show = !!r && (r.w > 0 || r.h > 0) && r.x < innerWidth && r.y < innerHeight && r.x + r.w > 0 && r.y + r.h > 0
      if (show && !seen) show = p.el.checkVisibility({ visibilityProperty: true }) && p.clips.every(c => { const b = liveRect(c); return r.x < b.x + b.w && r.y < b.y + b.h && r.x + r.w > b.x && r.y + r.h > b.y })
      p.dot.hidden = !show
      if (!show) { p.at = null; continue }
      const size = 22 / zoom
      let x = Math.max(2, Math.min(innerWidth - size - 2, r.x - size / 2)), y = Math.max(2, Math.min(innerHeight - size - 2, r.y - size / 2))
      while (used.some(u => Math.abs(u.x - x) < size * .8 && Math.abs(u.y - y) < size * .8)) x += size + 2
      used.push({ x, y })
      p.at = { x, y, w: size, h: size }
      place(p.dot, { x, y }, 0, zoom)
    }
  }
  const pinAt = (x, y) => pins.findLast(p => p.at && holds(p.at, x, y))

  // ---- Staying on top, and keeping the keyboard

  /** A dialog that opens later covers everything and can't be typed past, so the notes move into it. */
  function raise() {
    const [x, y] = mode === 'use' && uiRects[0] ? [uiRects[0].x + uiRects[0].w / 2, uiRects[0].y + uiRects[0].h / 2] : [innerWidth / 2, innerHeight / 2]
    const inPlace = host.isConnected && host.getClientRects().length
    if (inPlace && document.elementsFromPoint(x, y)[0] === host) return
    const dialogs = [...document.querySelectorAll('dialog:modal')], home = dialogs.findLast(d => d.contains(document.elementFromPoint(x, y))) ?? dialogs.at(-1) ?? document.documentElement
    if (!host.isConnected) return leave(true)
    if (host.parentNode !== home) home.moveBefore(host, null)
    try { host.hidePopover() } catch {}
    host.showPopover()
  }
  const guard = e => { if (e.target === host || e.relatedTarget === host) e.stopImmediatePropagation() }
  function keepKeyboard() {
    if (mode !== 'note' || quiet || !document.hasFocus()) return
    if (document.activeElement === host) { stolen = 0; return }
    if (stolen++ < 20) frame.focus({ preventScroll: true })
  }

  function tick() {
    if (!open) return
    if (!chrome.runtime?.id) return leave()      // the extension was updated or removed
    ticks++
    if (ready && !quiet) {
      if (ticks % 12 === 0) { raise(); if (!open) return; keepKeyboard() }
      // Nothing closed after a second and a half, so there is no need to hold the page.
      if (seen && heldFor < 90 && ++heldFor % 15 === 0 && !selected) {
        if (changed()) { heldFor = 90; port.postMessage({ t: 'held' }) } else if (heldFor === 90) port.postMessage({ t: 'loose' })
      }
      if (ticks % 20 === 0) {
        for (const p of pins) if (!p.el || !(seen ? seen.has(p.el) : p.el.isConnected)) { p.el = find(p); p.clips = p.el ? clips(p.el) : [] }
        const found = pins.filter(p => p.el).map(p => p.id).join()
        if (found !== lastFound) port.postMessage({ t: 'found', ids: (lastFound = found).split(',') })
        const page = pageInfo(), sight = inSight(), key = JSON.stringify([page, sight])
        if (key !== lastKey) { lastKey = key; port.postMessage({ t: 'page', page, sight }) }
      }
      if (pointed && !seen && !pointed.isConnected) pointed = null
      draw()
      drawPins()
      const now = selected && (selected.area ?? rectOf(selected.el)), key = now ? [now.x, now.y, now.w, now.h].map(Math.round).join() : ''
      if (key !== lastRect) { lastRect = key; if (now) port.postMessage({ t: 'rect', rect: now }) }
    }
    requestAnimationFrame(tick)
  }

  // ---- Talking to the frame

  const painted = () => new Promise(r => requestAnimationFrame(() => requestAnimationFrame(r)))
  async function hush(on) {
    quiet = on
    host.style.setProperty('opacity', on ? '0' : '1', 'important')
    if (on) await painted()
  }
  function setPins(list) {
    for (const p of pins) p.dot.remove()
    pins = list.map(p => {
      const dot = make('pin', layer)
      dot.textContent = p.n
      dot.hidden = true
      const pin = { ...p, dot, at: null }
      pin.el = find(pin)
      pin.clips = pin.el ? clips(pin.el) : []
      return pin
    })
    lastFound = null
    ticks = 19
    drawPins()
  }
  /** The next element up or down that has another size, so every step can be seen. */
  function step(up) {
    if (!selected || selected.area) return
    const from = rectOf(selected.el)
    if (up) {
      let el = above(selected.el)
      while (el && sameRect(rectOf(el), from) && above(el)) el = above(el)
      if (!el || el === selected.el) return
      selected.trail.push(selected.el)
      selected.el = el
      return true
    }
    let el = selected.trail.pop()
    for (let at = selected.el; !el && at;) {
      const kids = [...(shadow(at) ?? inner(at)?.body ?? at).children].filter(c => { const r = rectOf(c); return r.w && r.h && (!seen || seen.has(c)) })
      at = kids.findLast(c => holds(rectOf(c), selected.x, selected.y)) ?? kids[0]
      if (at && !sameRect(rectOf(at), from)) el = at
    }
    if (!el) return
    selected.el = el
    return true
  }
  function scroll({ x, y, dx, dy }) {
    release()
    for (let el = live(x, y); el; el = above(el)) {
      const root = el === el.ownerDocument.scrollingElement, s = el.ownerDocument.defaultView.getComputedStyle(el)
      if (!root && !/auto|scroll/.test(s.overflowX + s.overflowY)) continue
      const was = [el.scrollLeft, el.scrollTop]
      el.scrollBy({ left: root || /auto|scroll/.test(s.overflowX) ? dx : 0, top: root || /auto|scroll/.test(s.overflowY) ? dy : 0, behavior: 'instant' })
      if (el.scrollLeft !== was[0] || el.scrollTop !== was[1]) return
    }
  }

  const does = {
    async ready(m) {
      zoom = 1 / m.scale
      host.style.setProperty('--s', m.scale)
      if (m.picture && seen) {
        try {
          const b = await createImageBitmap(m.picture)
          still.width = b.width
          still.height = b.height
          still.getContext('2d').drawImage(b, 0, 0)
          const v = inSight()
          Object.assign(still.style, { left: v.x + 'px', top: v.y + 'px', width: v.w + 'px', height: v.h + 'px' })
          still.hidden = false
        } catch { release() }
      } else release()
      await does.mode(m)
      host.style.setProperty('visibility', 'visible', 'important')
      ready = true
      if (quiet) await hush(false)
    },
    mode(m) {
      // The frame repeats its mode when the bar changes size, which must not let go of a page that was just held.
      const using = mode === 'use'
      mode = m.mode
      uiRects = m.rects ?? uiRects
      layer.classList.toggle('using', mode === 'use')
      if (mode === 'use') { if (!using) release(); selected = pointed = shown = null }
      // In "Use page" only the bar catches the pointer, the rest goes to the page.
      frame.style.clipPath = mode === 'use' ? `path("${uiRects.map(r => `M${r.x} ${r.y}h${r.w}v${r.h}h${-r.w}z`).join('')}")` : 'none'
      if (mode === 'note') { if (document.activeElement !== host) before = document.activeElement; frame.focus({ preventScroll: true }) } else if (m.back) giveBack()
    },
    move({ x, y }) {
      const pin = x === undefined ? null : pinAt(x, y)
      if (!selected) shown = pin
      pointed = x === undefined || pin || selected ? null : hit(x, y)
      port.postMessage({ t: 'over', pin: pin?.id ?? null })
    },
    async pick({ x, y }) {
      const pin = pinAt(x, y)
      if (pin) return does.edit({ id: pin.id })
      selected = { el: hit(x, y), trail: [], x, y }
      await picked(describe(selected.el))
    },
    async area({ area }) { await picked(describeArea(area)) },
    step({ up }) { if (step(up)) port.postMessage({ t: 'stepped', spot: describe(selected.el) }) },
    /** Shows a saved note: scrolls to it and gives its place. */
    async edit({ id }) {
      const pin = pins.find(p => p.id === id)
      if (pin) { pin.el ??= find(pin); pin.clips = pin.el ? clips(pin.el) : [] }
      let r = pin && pinRect(pin)
      if (r && !seen && (r.y < 0 || r.y + Math.min(r.h, innerHeight) > innerHeight || r.x < 0 || r.x > innerWidth)) {
        pin.el.scrollIntoView({ block: 'center', inline: 'nearest', behavior: 'instant' })
        r = pinRect(pin)
      }
      selected = pin?.el ? { el: pin.el, area: pin.box && r, trail: [] } : null
      port.postMessage({ t: 'edit', id, rect: r })
    },
    show({ id }) { if (!selected) shown = pins.find(p => p.id === id) ?? null },
    done({ id }) { if (id && selected) bound.set(id, selected.el); selected = shown = null },
    pins({ list }) { setPins(list) },
    quiet: ({ on }) => hush(on),
    scroll,
    release,
    zoom({ scale }) { zoom = 1 / scale; host.style.setProperty('--s', scale) }
  }
  async function picked(spot) {
    pointed = shown = null
    const isStill = !!seen
    if (!isStill) await hush(true)       // the frame takes the picture, then shows everything again
    port.postMessage({ t: 'picked', spot, still: isStill, page: pageInfo(), sight: inSight() })
  }

  function giveBack() {
    if (before?.isConnected && before !== document.body && document.activeElement === host) before.focus({ preventScroll: true })
    else frame?.blur()
    before = null
  }
  const events = ['focusin', 'focusout', 'focus', 'blur']
  function leave(lost) {
    if (!open) return
    open = false
    giveBack()
    for (const e of events) removeEventListener(e, guard, true)
    removeEventListener('resize', release)
    host.remove()
    seen = selected = pointed = shown = port = null
    pins = []
    bound.clear()
    // A page that keeps throwing it out wins after a few times.
    if (lost && times++ < 5) chrome.runtime.sendMessage({ t: 'lost' }).catch(() => {})
  }

  const css = `
    :host { display: block !important; opacity: 1; }
    :host::backdrop { display: none !important; }
    * { box-sizing: border-box; }
    [hidden] { display: none !important; }
    canvas, .layer, iframe { position: absolute; inset: 0; border: 0; margin: 0; padding: 0; }
    iframe { width: 100%; height: 100%; background: transparent; color-scheme: light; pointer-events: auto; }
    .layer { overflow: hidden; font: 500 11px/1 -apple-system, "SF Pro Text", system-ui, sans-serif; }
    .layer > * { position: absolute; left: 0; top: 0; }
    .outline { --p: calc(1px * var(--s, 1)); border: calc(2 * var(--p)) solid ${inkOf.hover}; border-radius: calc(4 * var(--p)); box-shadow: 0 0 0 var(--p) #fffc, inset 0 0 0 var(--p) #fff9, 0 0 0 calc(2 * var(--p)) #0004; }
    .outline.noted { border-color: ${inkOf.note}; }
    .tag { zoom: var(--s, 1); display: flex; gap: 8px; padding: 5px 8px; border-radius: 7px; background: #000; color: #fff; white-space: nowrap; box-shadow: 0 0 0 1px #fff3, 0 2px 8px #0006; }
    .tag span + span { color: #9e9e9e; font-variant-numeric: tabular-nums; }
    .pin { zoom: var(--s, 1); min-width: 22px; height: 22px; padding: 0 5px; border-radius: 11px; background: ${inkOf.note}; color: #000; font-size: 12px; font-weight: 700; line-height: 22px; text-align: center; font-variant-numeric: tabular-nums; box-shadow: 0 0 0 1.5px #000, 0 0 0 2.5px #fff9, 0 2px 6px #0007; }
    .using .pin { opacity: .55; }
  `
  async function start() {
    if (open) return
    open = true
    mode = 'note'; quiet = ready = false; ticks = 0; lastKey = lastRect = ''; stolen = 0
    host = document.createElement('pinpoint-notes')
    host.popover = 'manual'
    for (const [k, v] of Object.entries({
      all: 'initial', position: 'fixed', inset: '0', width: '100vw', height: '100vh', 'max-width': 'none', 'max-height': 'none', margin: '0', padding: '0', border: '0',
      overflow: 'hidden', background: 'transparent', 'pointer-events': 'none', visibility: 'hidden', 'z-index': '2147483647', 'color-scheme': 'light', contain: 'strict', 'user-select': 'none',
      zoom: String(1 / (document.documentElement.currentCSSZoom || 1))
    })) host.style.setProperty(k, v, 'important')
    const root = host.attachShadow({ mode: 'closed' }), sheet = new CSSStyleSheet()
    sheet.replaceSync(css)
    root.adoptedStyleSheets = [sheet]
    still = document.createElement('canvas')
    still.hidden = true
    layer = document.createElement('div')
    layer.className = 'layer'
    outline = make('outline', layer)
    tag = make('tag', layer)
    tag.append(document.createElement('span'), document.createElement('span'))
    outline.hidden = tag.hidden = true
    frame = document.createElement('iframe')
    frame.title = 'Pinpoint'
    root.append(still, layer, frame)

    // Only the frame that got the same secret from the extension listens to this page.
    const token = [...crypto.getRandomValues(new Uint32Array(4))].join('-'), pipe = new MessageChannel()
    port = pipe.port1
    port.onmessage = e => does[e.data.t]?.(e.data)
    frame.addEventListener('load', () => frame.contentWindow.postMessage({ token }, chrome.runtime.getURL('').slice(0, -1), [pipe.port2]), { once: true })
    await chrome.runtime.sendMessage({ t: 'token', token })
    frame.src = chrome.runtime.getURL('frame.html');
    ([...document.querySelectorAll('dialog:modal')].at(-1) ?? document.documentElement).append(host)
    host.showPopover()
    for (const e of events) addEventListener(e, guard, true)
    addEventListener('resize', release)
    requestAnimationFrame(tick)
    const mine = host
    setTimeout(() => { if (open && !ready && host === mine) { leave(); chrome.runtime.sendMessage({ t: 'stuck' }).catch(() => {}) } }, 5000)
  }
  // Going back can bring up the page as it was, with Pinpoint in it. It only stays if it is still on.
  addEventListener('pageshow', e => { if (e.persisted && open) chrome.runtime.sendMessage({ t: 'on?' }).then(on => { if (!on) leave() }, () => leave()) })

  globalThis.pinpointPage = {
    /** Runs something at once that has to see the page without this layer. */
    through(f) {
      if (!open) return f()
      frame.style.pointerEvents = 'none'
      try { return f() } finally { frame.style.pointerEvents = '' }
    }
  }
  chrome.runtime.onMessage.addListener((m, sender, answer) => {
    if (sender.id !== chrome.runtime.id) return
    if (m.t === 'hold') { hold(); answer(true) }
    if (m.t === 'start') start().then(() => answer(true), e => { leave(); answer(String(e)) })
    if (m.t === 'hush') (open ? hush(m.on) : Promise.resolve()).then(() => answer(open))
    if (m.t === 'again') { if (open) port.postMessage({ t: 'again' }); answer(open) }
    if (m.t === 'leave') { leave(); answer(true) }
    if (m.t === 'open?') answer(open)
    return true
  })
})()

/**
 * Where typed text shows on the page, so it can be covered in pictures. Runs in every frame Chrome lets us into.
 * Gives squares where a field is really on top, so a menu that covers a field stays visible.
 */
export function fields() {
  // Pinpoint's own layer is on top of everything, so it steps aside while this looks.
  const through = globalThis.pinpointPage?.through ?? (f => f())
  const shadow = el => el.shadowRoot ?? globalThis.chrome?.dom?.openOrClosedShadowRoot?.(el)
  const plain = ['button', 'submit', 'reset', 'image', 'checkbox', 'radio', 'range', 'color', 'hidden']
  const found = [], frames = []
  const visit = root => {
    for (const el of root.children) {
      const t = el.localName
      if (t === 'iframe' || t === 'frame') frames.push(el)
      else if (t === 'input' ? !plain.includes(el.type) && el.value : t === 'textarea' ? el.value : t === 'select' || el.isContentEditable && !el.parentElement?.isContentEditable && el.textContent.trim()) found.push(el)
      const s = shadow(el)
      if (s) visit(s)
      visit(el)
    }
  }
  visit(document)

  const top = (el, x, y) => {
    let root = document
    for (let i = 0; i < 20; i++) {
      const at = root.elementFromPoint(x, y)
      if (!at) return false
      if (at === el || el.contains(at)) return true
      const s = shadow(at)
      if (!s || s === root) return false
      root = s
    }
    return false
  }
  const cells = el => {
    const r = el.getBoundingClientRect(), s = getComputedStyle(el), n = v => parseFloat(v) || 0
    const x = Math.max(0, r.left + n(s.borderLeftWidth)), y = Math.max(0, r.top + n(s.borderTopWidth))
    const x2 = Math.min(innerWidth, r.right - n(s.borderRightWidth)), y2 = Math.min(innerHeight, r.bottom - n(s.borderBottomWidth))
    if (x2 <= x || y2 <= y || s.visibility !== 'visible') return []
    const cols = Math.max(1, Math.round((x2 - x) / 16)), rows = Math.max(1, Math.floor((y2 - y) / 22)), w = (x2 - x) / cols, h = (y2 - y) / rows, out = []
    for (let i = 0; i < rows; i++) for (let j = 0, run = null; j < cols; j++) {
      const cx = x + j * w, cy = y + i * h
      if ([[.5, .5], [.1, .1], [.9, .1], [.1, .9], [.9, .9]].some(([a, b]) => top(el, cx + a * w, cy + b * h))) {
        if (run) run.w += w; else out.push(run = { x: cx, y: cy, w, h })
      } else run = null
    }
    return out
  }
  /** The colours behind the text, from the back to the front. Most often one, more where they let each other through. */
  const behind = el => {
    const all = []
    for (let up = el; up; up = up.parentElement ?? up.getRootNode().host) {
      const c = getComputedStyle(up).backgroundColor
      if (c !== 'transparent' && !/[,/] ?0\)$/.test(c)) all.unshift(c)
      if (all.length && !/^rgba|\//.test(all[0])) break
    }
    return all
  }
  return through(() => ({
    fields: found.flatMap(el => { const c = cells(el), colors = c.length ? behind(el) : []; return c.map(r => ({ ...r, colors })) }),
    frames: frames.map(el => {
      const r = el.getBoundingClientRect(), s = getComputedStyle(el), k = el.offsetWidth ? r.width / el.offsetWidth : 1
      let id = -1
      try { id = chrome.runtime.getFrameId(el) } catch {}
      return { id, k, x: r.left + (el.clientLeft + parseFloat(s.paddingLeft)) * k, y: r.top + (el.clientTop + parseFloat(s.paddingTop)) * k, cells: cells(el) }
    })
  }))
}

/** Puts the answers of all frames together, in the coordinates of the page. A frame that couldn't be looked into is covered. */
export function covered(answers) {
  const by = new Map(answers.map(a => [a.frameId, a.result])), out = []
  const add = (id, x, y, k, inside, depth) => {
    const a = by.get(id)
    if (!a || depth > 8) return false
    const clip = r => {
      const c = { ...r, x: x + r.x * k, y: y + r.y * k, w: r.w * k, h: r.h * k }
      if (!inside) return [c]
      const x2 = Math.min(c.x + c.w, inside.x + inside.w), y2 = Math.min(c.y + c.h, inside.y + inside.h)
      c.x = Math.max(c.x, inside.x); c.y = Math.max(c.y, inside.y); c.w = x2 - c.x; c.h = y2 - c.y
      return c.w > 0 && c.h > 0 ? [c] : []
    }
    out.push(...a.fields.flatMap(clip))
    for (const f of a.frames) {
      const seen = f.cells.flatMap(clip)
      if (!seen.length) continue
      const left = Math.min(...seen.map(c => c.x)), up = Math.min(...seen.map(c => c.y))
      const box = { x: left, y: up, w: Math.max(...seen.map(c => c.x + c.w)) - left, h: Math.max(...seen.map(c => c.y + c.h)) - up }
      if (!add(f.id, x + f.x * k, y + f.y * k, k * f.k, box, depth + 1)) out.push(...seen.map(c => ({ ...c, frame: true })))
    }
    return true
  }
  add(0, 0, 0, 1, null, 0)
  return out
}

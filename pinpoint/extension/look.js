/**
 * Finds the React, Vue or Svelte parts an element belongs to, and the file they are written in.
 * Runs inside the page, where those are kept, so it can't use anything outside itself.
 * paths: which elements, as made by page.js, or null for everything in view.
 */
export function look(paths) {
  const own = (el, start) => { for (const k in el) if (k.startsWith(start)) return el[k] }

  function name(fiber) {
    let t = fiber.type
    if (!t || typeof t === 'string') return ''
    if (t.type) t = t.type              // memo
    if (t.render) t = t.render          // forwardRef
    if (typeof t !== 'function') return ''
    const n = String(fiber.type.displayName || t.displayName || t.name || '')
    // Names of one or two letters come from a build that shortened them.
    return n.length < 3 || /(Provider|Boundary|Router|Context|Consumer)$/.test(n) ? '' : n.slice(0, 60)
  }

  /** The file part of an address in a stack, if it is one of the project's own source files. */
  function source(address) {
    let f = String(address)
    try {
      if (/^https?:/.test(f)) f = decodeURIComponent(new URL(f).pathname).replace(/^\/@fs(?=\/)/, '')
      else if (/^file:/.test(f)) f = decodeURIComponent(new URL(f).pathname)
    } catch { return null }
    f = f.replace(/^webpack-internal:\/{2,3}(\([\w-]+\)\/)?(\.\/)?/, '').split('?')[0]
    return !/\.(jsx?|tsx?|mjs|vue|svelte)$/.test(f) || /node_modules|\/_next\/|\/static\/|\/assets\/|\/dist\/|\.vite\/|\/@|[.-]min\.|webpack|bundle|chunk|^\w+:/.test(f) ? null : f.slice(-200)
  }

  /** React 18 keeps the exact place. React 19 keeps a stack, whose line numbers are for the built file, so only the file is used. */
  function written(fiber) {
    const s = fiber._debugSource
    if (s?.fileName) { const file = source(s.fileName); return file && { file, line: Number(s.lineNumber) || undefined } }
    const stack = fiber._debugStack?.stack
    if (typeof stack !== 'string') return null
    for (const line of stack.split('\n').slice(1, 12)) {
      const m = /(?:^|[\s(])([a-z][\w-]*:\/\/\S+?|\/\S+?):\d+:\d+\)?$/i.exec(line.trim()), file = m && source(m[1])
      if (file) return { file }
    }
    return null
  }

  function info(el) {
    for (let up = el; up; up = up.parentElement) {
      const fiber = own(up, '__reactFiber$') ?? own(up, '__reactInternalInstance$')
      if (fiber) {
        const parts = [], seen = new Set()
        let from = null
        for (let f = fiber; f && !seen.has(f) && seen.size < 200; f = f.return) {
          seen.add(f)
          const n = name(f)
          if (n && n !== parts.at(-1) && parts.length < 5) parts.push(n)
          from ??= written(f)
        }
        return { parts, ...from }
      }
      const vue = up.__vueParentComponent
      if (vue) {
        const parts = []
        for (let v = vue; v && parts.length < 5; v = v.parent) { const n = v.type?.__name || v.type?.name; if (n) parts.push(String(n).slice(0, 60)) }
        return { parts, file: vue.type?.__file && source(vue.type.__file) || undefined }
      }
      const at = up.__svelte_meta?.loc
      if (at?.file) return { parts: [], file: source(at.file) ?? undefined, line: Number(at.line) || undefined }
    }
    return null
  }

  const out = {}
  const add = (path, el) => { try { const i = info(el); if (i && (i.parts.length || i.file)) out[path] = i } catch {} }
  const inner = el => { try { return el.contentDocument?.documentElement } catch {} }

  if (paths) {
    for (const p of paths) {
      let el = document.documentElement
      for (const s of p.split('/').slice(1)) {
        el = s === 'f' ? inner(el) : s === 's' ? el.shadowRoot : el?.children[s]
        if (!el) break
      }
      if (el?.nodeType === 1) add(p, el)
    }
    return out
  }
  let left = 60000
  const visit = (el, path) => {
    if (left-- < 0) return
    const r = el.getBoundingClientRect(), view = el.ownerDocument.defaultView
    if (r.width && r.height && r.bottom > 0 && r.right > 0 && r.top < view.innerHeight && r.left < view.innerWidth) add(path, el)
    if (el.shadowRoot) [...el.shadowRoot.children].forEach((c, i) => visit(c, `${path}/s/${i}`))
    const doc = el.localName === 'iframe' && inner(el)
    if (doc) visit(doc, path + '/f');
    [...el.children].forEach((c, i) => visit(c, `${path}/${i}`))
  }
  visit(document.documentElement, '')
  return out
}

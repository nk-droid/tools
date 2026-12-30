// Names an element: a short selector that finds it again, its useful classes, its visible text and its looks.
globalThis.PinpointFind ??= (() => {
  const testIds = ['data-testid', 'data-test-id', 'data-test', 'data-cy', 'data-qa']
  const buttons = ['button', 'submit', 'reset', 'image']
  const attr = v => '"' + v.replace(/["\\]/g, '\\$&') + '"'
  const cut = (s, n) => (s = s.replace(/\s+/g, ' ').trim()).length > n ? s.slice(0, n - 1).trimEnd() + '…' : s
  const tag = el => el.localName

  /** Ids that a library makes up change with every load. */
  const usefulId = id => !!id && id.length < 50 && /^[A-Za-z][\w-]*$/.test(id) && !/\d{4,}|^(radix|headlessui|react-aria|mantine|chakra|_r_|mui-\d)/.test(id)

  /** Leaves out names made by styling tools, like css-1x2y3z. */
  const usefulClass = c => c.length < 50 && !/^(css|jsx|svelte|jss|emotion|astro)-?(?=[\w-]*\d)[\w-]+$|^sc-\w{5,}$/.test(c)
  const classes = el => [...el.classList].filter(usefulClass)
  /** Classes that read well in a selector, unlike "hover:bg-[#fff]". */
  const plain = el => classes(el).filter(c => /^[A-Za-z_][\w-]*$/.test(c))

  function names(el) {
    const t = tag(el), out = []
    for (const a of testIds) { const v = el.getAttribute(a); if (v && v.length < 60) out.push(`[${a}=${attr(v)}]`) }
    if (usefulId(el.id)) out.push('#' + CSS.escape(el.id))
    const c = plain(el).slice(0, 6).map(x => '.' + CSS.escape(x))
    out.push(...c.map(x => t + x))
    if (c.length > 1) out.push(t + c.slice(0, 2).join(''), t + c.slice(0, 3).join(''))
    for (const a of ['name', 'aria-label', 'href']) { const v = el.getAttribute(a); if (v && v.length < 40 && !/[\n?]/.test(v)) out.push(`${t}[${a}=${attr(v)}]`) }
    return out
  }

  function step(el) {
    const same = [...(el.parentNode?.children ?? [])].filter(x => tag(x) === tag(el)), c = plain(el)[0]
    return CSS.escape(tag(el)) + (c ? '.' + CSS.escape(c) : '') + (same.length > 1 ? `:nth-of-type(${same.indexOf(el) + 1})` : '')
  }

  /** The shortest selector that finds only this element in its document or shadow root. */
  function selector(el, root = el.getRootNode()) {
    const only = s => { try { const l = root.querySelectorAll(s); return l.length === 1 && l[0] === el } catch { return false } }
    const own = [...names(el), tag(el)]
    const alone = own.find(only)
    if (alone) return alone
    let path = step(el)
    if (only(path)) return path
    for (let up = el.parentElement; up; up = up.parentElement) {
      for (const n of names(up)) for (const s of [...own, path]) if (only(`${n} ${s}`)) return `${n} ${s}`
      path = `${step(up)} > ${path}`
      if (only(path)) return path
    }
    return path
  }

  const isField = el => {
    const t = tag(el)
    return t === 'textarea' || t === 'select' || t === 'input' && !buttons.includes(el.type) || el.isContentEditable === true
  }

  const visible = el => !el.isConnected || el.checkVisibility?.() !== false

  /** The words inside it, without those in fields. If all of it is hidden by now, its hidden words count too. */
  function words(el, max) {
    const shown = visible(el)
    let out = '', seen = 0
    const read = n => {
      if (out.length > max * 2 || ++seen > 400) return
      if (n.nodeType === 3) { out += n.data; return }
      if (n.nodeType !== 1 && n.nodeType !== 11) return
      if (n.nodeType === 1) {
        out += ' '
        if (['script', 'style', 'noscript', 'template', 'svg'].includes(tag(n)) || isField(n)) return
        if (shown && !visible(n)) return
      }
      for (const c of n.shadowRoot && tag(n) !== 'slot' ? n.shadowRoot.childNodes : n.childNodes) read(c)
      out += ' '
    }
    read(el)
    return cut(out, max)
  }

  /** What can be read on it. Never what was typed or chosen in a field. */
  function text(el, max = 60) {
    const t = tag(el), named = el.getAttribute('aria-label') || ''
    if (t === 'input' && buttons.includes(el.type)) return cut(el.value || named, max)
    if (isField(el)) return cut(el.getAttribute('placeholder') || named, max)
    if (t === 'img') return cut(el.getAttribute('alt') || '', max)
    // A big part of the page goes by its heading, not by everything in it.
    if (el.getElementsByTagName('*').length > 12) {
      if (named) return cut(named, max)
      for (const h of el.querySelectorAll('h1, h2, h3, h4, legend, caption')) { const head = words(h, max); if (head) return head }
      max = Math.min(max, 40)
    }
    return words(el, max) || cut(named || el.getAttribute('title') || '', max)
  }

  /** "button#buy.btn.btn-primary" */
  const label = (el, max = 5) => tag(el) + (usefulId(el.id) ? '#' + el.id : '') + classes(el).slice(0, max).map(c => '.' + c).join('')

  const hex = c => {
    const m = /^rgba?\((\d+), (\d+), (\d+)(?:, ([\d.]+))?\)$/.exec(c)
    if (!m) return c
    const two = n => Math.round(n).toString(16).padStart(2, '0')
    return '#' + m.slice(1, 4).map(two).join('') + (m[4] === undefined ? '' : two(m[4] * 255))
  }
  const clear = c => !c || c === 'transparent' || /[,/] ?0\)$/.test(c)

  /** What is behind an element: its own background, or that of the nearest one that has any. known saves asking twice. */
  function background(el, known) {
    if (!el) return ''
    if (known?.has(el)) return known.get(el)
    const s = el.ownerDocument.defaultView.getComputedStyle(el), image = s.backgroundImage
    const found = image !== 'none' ? image.startsWith('url') ? 'a picture' : 'a gradient' : clear(s.backgroundColor) ? background(el.parentElement ?? el.getRootNode().host, known) : hex(s.backgroundColor)
    known?.set(el, found)
    return found
  }

  /** The looks that matter for a visual fix, as the browser worked them out. */
  function looks(el, known) {
    const s = el.ownerDocument.defaultView.getComputedStyle(el), out = {}
    out.font = s.fontSize
    out.weight = s.fontWeight
    out.color = hex(s.color)
    out.background = background(el, known)
    for (const [k, v] of [['padding', s.padding], ['margin', s.margin], ['radius', s.borderRadius]]) if (v && !/^0(px)?$/.test(v)) out[k] = v
    if (/flex|grid/.test(s.display) && s.gap && s.gap !== 'normal') out.gap = s.gap
    return out
  }

  return { selector, step, label, text, looks, isField, usefulId, usefulClass, hex }
})()

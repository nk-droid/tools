// Finds the questions of a form and puts answers in. It never presses a button that sends something.
globalThis.paperworkForm ??= (() => {
  const wait = ms => new Promise(r => setTimeout(r, ms))
  const plain = s => (s ?? '').toLowerCase().replace(/[^\p{L}\p{N}]/gu, '')
  const clean = s => (s ?? '').replace(/\s+/g, ' ').replace(/\((required|optional)\)/gi, '').replace(/[*✱]/g, '').trim().slice(0, 600)
  const needed = s => /[*✱]|\(required\)/i.test(s ?? '')
  const text = e => e?.innerText ?? e?.textContent ?? ''
  const seen = e => { const r = e.getBoundingClientRect(); return r.width > 1 && r.height > 1 && getComputedStyle(e).visibility !== 'hidden' }
  const byIds = (e, a) => (e.getAttribute(a) ?? '').split(/\s+/).filter(Boolean).map(i => text(e.getRootNode().getElementById?.(i))).join(' ').trim()

  /** The words above or before a field, from the closest box that holds nothing else to fill in. */
  function around(e, own) {
    for (let box = e.parentElement, i = 0; box && i < 9; box = box.parentElement, i++) {
      if ([...box.querySelectorAll('input:not([type=hidden]),textarea,select')].some(x => !own.includes(x) && seen(x))) return ''
      for (const l of box.querySelectorAll('legend,label,h3,h4,h5,[class*="label" i],[class*="question" i],[class*="title" i]')) {
        if (own.some(x => l.contains(x)) || own.some(x => [...(x.labels ?? [])].includes(l) && ['radio', 'checkbox'].includes(x.type)) || l.closest('[role=radio],[role=checkbox],button')) continue
        if (clean(text(l))) return text(l)
      }
    }
    return ''
  }
  const labelOf = (e, own = [e]) => {
    const l = [...(e.labels ?? [])].map(text).join(' ').trim()
    return (own.length === 1 && l) || byIds(e, 'aria-labelledby') || e.getAttribute('aria-label') || around(e, own) || e.getAttribute('placeholder') || e.name || ''
  }
  // The label of an upload is often only its button, so then what is above it counts.
  const button = /\b(attach|choose|select|upload|browse|drop|drag)\b.*/i
  const fileLabel = e => [labelOf(e), byIds(e.closest('[role=group][aria-labelledby]') ?? e, 'aria-labelledby'), around(e, [e])].map(l => [l, clean(l).replace(button, '').trim()]).find(([, l]) => l)?.map((l, i) => i ? l : needed(l) ? '*' : '').reverse().join('') ?? 'File'
  const choiceName = e => clean([...(e.labels ?? [])].map(text).join(' ') || byIds(e, 'aria-labelledby') || e.getAttribute('aria-label') || text(e) || e.value)

  /** Everything that can be filled in, with what is asked. */
  function fields() {
    const out = [], groups = new Map(), taken = new Set()
    const add = (el, kind, label, more = {}) => {
      const l = clean(label)
      if (l) out.push({ key: 'f' + out.length, el, kind, label: l, options: [], required: needed(label) || !!el.required || el.getAttribute?.('aria-required') === 'true', ...more })
    }
    for (const e of document.querySelectorAll('input,textarea,select,[role=radio],[role=checkbox],button')) {
      if (taken.has(e) || e.disabled || e.closest('[aria-hidden=true]')) continue
      const type = e.localName === 'input' ? e.type : e.localName, role = e.getAttribute('role')
      if (type === 'file') { const l = fileLabel(e); if (!/autofill|parse/i.test(l)) add(e, 'file', l, { done: e.files.length > 0 }); continue }
      if (['radio', 'checkbox'].includes(role ?? type) && type !== 'button' || role === 'radio' || role === 'checkbox') {
        if (![e, ...(e.labels ?? [])].some(seen)) continue
        const box = e.closest('fieldset,[role=radiogroup],[role=group]'), many = (role ?? type) === 'checkbox', k = e.name ? 'n' + e.name : box ?? e
        if (!groups.has(k)) groups.set(k, { many, box, all: [] })
        groups.get(k).all.push(e); continue
      }
      if (type === 'button') {                       // Yes and No as two buttons next to each other
        const pair = [...(e.parentElement?.children ?? [])].filter(b => b.localName === 'button')
        if (pair.length !== 2 || pair.map(b => plain(text(b))).join() !== 'yes,no') continue
        pair.forEach(b => taken.add(b))
        add(e.parentElement, 'choice', around(e.parentElement, [...e.parentElement.querySelectorAll('input')]), { options: ['Yes', 'No'], buttons: pair, done: pair.some(b => b.getAttribute('aria-pressed') === 'true' || /active|selected/i.test(b.className)) })
        e.parentElement.querySelectorAll('input').forEach(x => taken.add(x)); continue
      }
      if (['hidden', 'submit', 'button', 'reset', 'image', 'password', 'search', 'range', 'color'].includes(type) || !seen(e)) continue
      if (type === 'select') { add(e, 'choice', labelOf(e), { options: [...e.options].filter(o => o.value && !o.disabled).map(o => clean(o.text)), done: !!e.value && e.selectedIndex > 0 }); continue }
      if (role === 'combobox') { const c = e.closest('[class*="control"]'); add(e, 'choice', labelOf(e), { list: true, done: !!e.value || !!c?.querySelector('[class*="single-value" i],[class*="singleValue"]') }); continue }
      add(e, type === 'textarea' ? 'long' : 'text', labelOf(e), { done: !!e.value.trim(), number: type === 'number' })
    }
    for (const { many, box, all } of groups.values()) {
      const one = all.length === 1 && many, label = one ? choiceName(all[0]) : (box && (clean(text(box.querySelector('legend'))) && text(box.querySelector('legend')) || byIds(box, 'aria-labelledby') || box.getAttribute('aria-label'))) || around(all[0], all)
      add(all[0], many ? 'many' : 'choice', label || (one ? '' : choiceName(all[0])), { options: one ? [] : all.map(choiceName), choices: all, single: one, done: all.some(x => x.checked || x.getAttribute('aria-checked') === 'true'), required: needed(label) || all.some(x => x.required) || box?.getAttribute('aria-required') === 'true' })
    }
    // In the order of the page.
    return out.sort((a, b) => a.el.compareDocumentPosition(b.el) & 4 ? -1 : 1).map((f, i) => ({ ...f, key: 'f' + i }))
  }

  const fire = (e, ...names) => names.forEach(n => e.dispatchEvent(new Event(n, { bubbles: true })))
  const press = e => { for (const n of ['pointerdown', 'mousedown', 'pointerup', 'mouseup']) e.dispatchEvent(new (n.startsWith('p') ? PointerEvent : MouseEvent)(n, { bubbles: true, cancelable: true, button: 0 })); e.click() }
  function type(e, v) {
    e.focus()
    Object.getOwnPropertyDescriptor(e.localName === 'textarea' ? HTMLTextAreaElement.prototype : HTMLInputElement.prototype, 'value').set.call(e, v)
    fire(e, 'input', 'change')
  }
  const pick = (all, v, name) => { const p = plain(v); return all.find(o => plain(name(o)) === p) ?? (l => l.length === 1 ? l[0] : null)(all.filter(o => plain(name(o)).startsWith(p))) }

  /** True when the answer is in. Otherwise the field is left as it was. */
  async function put(f, v) {
    if (f.buttons) { const b = pick(f.buttons, v, text); b?.click(); return !!b }
    if (f.choices) { const o = pick(f.choices, v, choiceName); if (o && !(o.checked || o.getAttribute('aria-checked') === 'true')) o.click(); return !!o }
    if (f.el.localName === 'select') { const o = pick([...f.el.options], v, o => clean(o.text)); if (o) { f.el.value = o.value; fire(f.el, 'input', 'change') } return !!o }
    if (f.list) {
      const shown = () => { const id = f.el.getAttribute('aria-controls') ?? f.el.getAttribute('aria-owns'), box = id ? document.getElementById(id) : null; return [...(box ?? document).querySelectorAll('[role=option]')].filter(seen) }
      press(f.el.closest('[class*="control"]') ?? f.el); f.el.focus(); await wait(150)
      let o = pick(shown(), v, text)
      if (!o && !f.el.readOnly) {
        const words = v.split(',')[0].trim(); type(f.el, words)
        for (let i = 0; i < 12 && !o; i++) { await wait(200); const l = shown(); o = pick(l, v, text) ?? pick(l, words, text) ?? (/^(yes|no)$/i.test(words) ? null : l.find(x => plain(text(x)).startsWith(plain(words)))) }
      }
      if (o) { press(o); await wait(80); return true }
      if (!f.el.readOnly) type(f.el, '')
      f.el.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true })); f.el.blur(); return false
    }
    if (f.number && !/^\d+(\.\d+)?$/.test(v)) return false
    type(f.el, v); f.el.blur()
    return f.el.value.replace(/\r/g, '').trim() === v.trim() || f.el.type === 'tel' && plain(f.el.value).endsWith(plain(v).slice(-8))
  }
  function attach(f, name, data) {
    const bytes = Uint8Array.from(atob(data), c => c.charCodeAt(0)), t = new DataTransfer()
    t.items.add(new File([bytes], name, { type: 'application/pdf' }))
    f.el.files = t.files; fire(f.el, 'input', 'change')
    return true
  }
  /** A form someone applies with: some fields, and a place for an email address or a resume. */
  const isForm = l => l.length > 2 && l.some(f => f.kind === 'file' || /e-?mail/i.test(f.label)) && l.some(f => /name/i.test(f.label))
  return { fields, put, attach, isForm }
})()

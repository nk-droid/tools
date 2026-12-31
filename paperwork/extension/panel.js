// The small panel on an application form. Only a real click on it asks Paperwork for anything of yours.
if (globalThis.paperworkPanel) { /* it's here already */ } else {
  const form = globalThis.paperworkForm, ask = m => chrome.runtime.sendMessage(m).catch(() => ({ ok: false, problem: 'Reload this page to use Paperwork again' }))
  let host, root, hello, filled, busy = false, asked = '', open = true

  const make = (name, props = {}, ...inside) => { const e = Object.assign(document.createElement(name), props); e.append(...inside.filter(x => x != null)); return e }
  const button = (words, main, f) => { const b = make('button', { textContent: words, className: main ? 'main' : '', type: 'button' }); b.addEventListener('click', e => { if (e.isTrusted) f() }); return b }
  const css = `
    :host { all: initial } * { box-sizing: border-box; font-family: -apple-system, system-ui, sans-serif }
    section { width: 300px; color: #ccc; background: #1c1c1e; border: 1px solid #ffffff24; border-radius: 14px; box-shadow: 0 10px 34px #0007; padding: 14px; font-size: 13px; line-height: 1.4 }
    header { display: flex; align-items: center; gap: 8px; color: #fff; font-weight: 650; margin-bottom: 10px } header span { flex: 1 }
    button { border: 0; border-radius: 99px; padding: 7px 14px; font-size: 13px; font-weight: 600; color: #fff; background: #ffffff22; cursor: pointer } button:hover { background: #ffffff38 }
    button.main { background: #fff; color: #000 } button.x { background: none; padding: 2px 6px; color: #999; font-size: 15px } button:disabled { opacity: .45; cursor: default }
    select { width: 100%; padding: 7px 8px; border-radius: 8px; border: 1px solid #ffffff22; background: #2a2a2d; color: #fff; font-size: 13px; margin-bottom: 10px }
    .row { display: flex; gap: 8px; align-items: center } .quiet { color: #999; font-size: 12px; margin: 8px 0 0 } .warn { color: #ffad4d } .good { color: #6bd994 }
    ul { list-style: none; margin: 8px 0 10px; padding: 0; max-height: 210px; overflow: auto } li { padding: 6px 8px; border-radius: 8px; cursor: pointer; color: #fff } li:hover { background: #ffffff14 } li small { display: block; color: #999; font-size: 11.5px }
    .pill { border-radius: 99px; background: #1c1c1e; border: 1px solid #ffffff24; box-shadow: 0 6px 20px #0006 }`

  function draw() {
    if (!host) {
      host = document.createElement('div'); root = host.attachShadow({ mode: 'closed' })
      // Inside a frame the window can be as tall as the form, so the panel stays at its top.
      host.style.cssText = `position:${window === top ? 'fixed' : 'absolute'};right:16px;${window === top ? 'bottom' : 'top'}:16px;z-index:2147483647`
      document.documentElement.append(host)
    }
    const box = make('section')
    root.replaceChildren(make('style', { textContent: css }))
    if (!open) { const b = button('Paperwork', false, () => { open = true; draw() }); b.className = 'pill'; return root.append(b) }
    const x = button('×', false, () => { open = false; draw() }); x.className = 'x'; x.setAttribute('aria-label', 'Close')
    box.append(make('header', {}, make('span', { textContent: 'Paperwork' }), x))
    if (!hello?.ok) box.append(make('div', { className: 'warn', textContent: hello?.problem ?? 'Paperwork didn\'t answer' }))
    else if (!hello.jobs?.length) box.append(make('div', { textContent: 'No job is ready to apply to. Prepare one in Paperwork first.' }))
    else {
      const pick = make('select', { ariaLabel: 'Which job' }, make('option', { value: '', textContent: 'Which job is this?' }), ...hello.jobs.map(j => make('option', { value: j.id, textContent: `${j.company}: ${j.title}` })))
      pick.value = hello.job ?? ''; pick.addEventListener('change', () => { hello.job = pick.value; filled = null; draw() }); box.append(pick)
      if (filled?.problem) box.append(make('div', { className: 'warn', textContent: filled.problem }))
      else if (filled) {
        box.append(make('div', { className: 'good', textContent: `Filled in ${filled.done}` + (filled.left.length ? '' : '. Check it, then submit') }))
        if (filled.left.length) box.append(make('div', { className: 'quiet', textContent: `${filled.left.length} left for you` }), make('ul', {}, ...filled.left.map(l => { const i = make('li', {}, l.label.length > 90 ? l.label.slice(0, 88) + '…' : l.label, make('small', { textContent: l.why })); i.addEventListener('click', () => { l.el.scrollIntoView({ block: 'center', behavior: 'smooth' }); l.el.focus?.({ preventScroll: true }) }); return i })))
      }
      const go = button(busy ? 'Filling in' : filled ? 'Fill in the rest' : 'Fill in this form', !filled, fill); go.disabled = busy || !hello.job
      const sent = filled && !filled.problem ? button('I sent it', false, async () => { const r = await ask({ type: 'sent', job: hello.job }); filled = r.ok ? null : { problem: r.problem }; if (r.ok) { hello.jobs = hello.jobs.filter(j => j.id !== hello.job); hello.job = ''; open = false } draw() }) : null
      box.append(make('div', { className: 'row' }, go, sent), make('div', { className: 'quiet', textContent: 'It never presses Submit.' }))
    }
    root.append(box)
  }

  async function fill() {
    if (busy) return
    busy = true; draw()
    // What you typed yourself stays.
    const all = form.fields(), empty = all.filter(f => !f.done), left = []
    const r = await ask({ type: 'fill', job: hello.job, fields: empty.map(({ key, label, kind, options, required, single }) => ({ key, label, kind: single ? 'many' : kind, options, required })) })
    if (!r?.ok) filled = { problem: r?.problem ?? 'Paperwork didn\'t answer' }
    else {
      const by = new Map(empty.map(f => [f.key, f])); let done = 0
      for (const { key, value } of r.values ?? []) { const f = by.get(key); let ok = false; try { ok = await form.put(f, value) } catch { /* the page changed */ } if (ok) done++; else left.push({ el: f.el, label: f.label, why: `Your answer: ${value.slice(0, 80)}`, key }) }
      for (const { key, name, data } of r.files ?? []) { const f = by.get(key); try { form.attach(f, name, data); done++ } catch { left.push({ el: f.el, label: f.label, why: 'Add the file yourself', key }) } }
      for (const l of r.left ?? []) if (by.get(l.key).required || l.why !== 'Not needed') left.push({ ...l, el: by.get(l.key).el })
      left.sort((a, b) => a.key.slice(1) - b.key.slice(1)); filled = { done, left }
    }
    busy = false; draw()
  }

  async function show(always) {
    const l = form.fields()
    if (!always && !form.isForm(l)) return false
    if (always && window !== top && !form.isForm(l)) return false
    hello = await ask({ type: 'hello' }); open = always || !!hello?.job
    if (always || hello?.ok && hello.jobs?.length) draw()
    return true
  }
  globalThis.paperworkPanel = { show }
  chrome.runtime.onMessage.addListener(m => { if (m?.type === 'show') { filled = null; show(true) } })
  // These sites build the form after the page is there, and change the address without loading a page.
  if (/(^|\.)(greenhouse\.io|ashbyhq\.com|lever\.co|workable\.com)$/.test(location.hostname)) setInterval(async () => {
    if (asked === location.href || document.hidden) return
    if (host && asked && asked !== location.href) { host.remove(); host = null; filled = null; asked = '' }
    if (form.isForm(form.fields())) { asked = location.href; await show(false) }
  }, 900)
}

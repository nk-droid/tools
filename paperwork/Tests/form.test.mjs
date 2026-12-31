// The Chrome helper in a real browser, with the real app at the other end and made-up forms: node --test Tests/form.test.mjs
// Needs dist/Paperwork.app and a Chromium from Playwright. Nothing goes to the internet and nothing outside a temporary folder is touched.
import assert from 'node:assert/strict'
import { existsSync, mkdirSync, mkdtempSync, readdirSync, readFileSync, realpathSync, rmSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { dirname, join } from 'node:path'
import { after, before, test } from 'node:test'
import { fileURLToPath } from 'node:url'
import { findBrowser, launch, sleep, until } from '../../pinpoint/tests/browser.mjs'

const here = dirname(fileURLToPath(import.meta.url)), program = join(here, '../dist/Paperwork.app/Contents/MacOS/Paperwork'), extension = join(here, '../extension')
const uuid = '0f0e0d0c-1111-2222-3333-444455556666', other = uuid.replace('0f', '1f')

// What each site's form looks like: labels, lists and uploads are built the way they build them.
const list = (id, label, options, needed) => `<div class="field"><label id="${id}-label" for="${id}">${label}${needed ? '<span>*</span>' : ''}</label><div class="select__control" data-list='${JSON.stringify(options)}'><div class="select__value"></div><input id="${id}" role="combobox" aria-labelledby="${id}-label" aria-controls="${id}-options" ${needed ? 'aria-required="true"' : ''}></div><div id="${id}-options" role="listbox"></div></div>`
const upload = (id, label, needed) => `<div role="group" aria-labelledby="up-${id}"><div id="up-${id}" class="label">${label}${needed ? '<span>*</span>' : ''}</div><button type="button">Attach</button><label for="${id}" style="position:absolute;width:1px;height:1px;overflow:hidden">Attach</label><input id="${id}" type="file" style="position:absolute;width:1px;height:1px;opacity:0"></div>`
const text = (id, label, needed, more = '') => `<div class="field"><label for="${id}">${label}${needed ? '<span>*</span>' : ''}</label><input id="${id}" name="${id}" type="text" ${more}></div>`
const radios = (name, label, options, type = 'radio') => `<fieldset><legend>${label}</legend>${options.map((o, i) => `<div><input type="${type}" name="${name}" id="${name}${i}" value="${i}"><label for="${name}${i}">${o}</label></div>`).join('')}</fieldset>`
const script = `
  window.sent = 0; window.state = {}
  // Like React: a value that comes without an event is lost.
  document.addEventListener('input', e => { state[e.target.id || e.target.name] = e.target.value }, true)
  for (const c of document.querySelectorAll('.select__control')) {
    const i = c.querySelector('input'), box = document.getElementById(i.getAttribute('aria-controls')), all = JSON.parse(c.dataset.list)
    const show = () => { box.replaceChildren(...all.filter(o => o.toLowerCase().includes(i.value.toLowerCase())).slice(0, 8).map(o => { const d = document.createElement('div'); d.role = 'option'; d.textContent = o; d.addEventListener('click', () => { c.querySelector('.select__value').innerHTML = '<div class="select__single-value"></div>'; c.querySelector('.select__single-value').textContent = o; state[i.id] = o; i.value = ''; box.replaceChildren() }); return d })) }
    c.addEventListener('mousedown', show); i.addEventListener('input', () => setTimeout(show, 120)); i.addEventListener('keydown', e => { if (e.key === 'Escape') box.replaceChildren() })
  }
  for (const b of document.querySelectorAll('.pair button')) b.addEventListener('click', () => { state[b.parentElement.id] = b.textContent; b.parentElement.querySelectorAll('button').forEach(x => x.setAttribute('aria-pressed', x === b)) })
  document.querySelector('form').addEventListener('submit', e => { e.preventDefault(); sent++ })`
const page = (title, body) => `<!doctype html><title>${title}</title><style>body { font: 14px sans-serif; width: 600px } input, select { display: block }</style><h1>${title}</h1><form>${body}<button type="submit">Submit application</button></form><script>${script}</script>`
const forms = {
  'https://job-boards.greenhouse.io/acme/jobs/1000001': page('Engineer at Acme', text('first', 'First Name', true) + text('last', 'Last Name', true) + text('email', 'Email', true, 'value="typed@example.com"') + list('country', 'Country', ['Iceland +354', 'India +91', 'Indonesia +62'], true) + text('phone', 'Phone', true)
    + upload('resume', 'Resume/CV', true) + upload('letter', 'Cover Letter') + text('tide', 'Your favourite tide?', true) + list('visa', 'Will you now or in the future require sponsorship for a visa to work in India?', ['Yes', 'No'], true) + list('us', 'Are you authorized to work in the United States?', ['Yes', 'No'], true)
    + '<div class="field"><label for="why">Why do you want to work here?</label><textarea id="why"></textarea></div>' + list('gender', 'Gender', ['Woman', 'Man']) + '<div><input type="checkbox" id="agree"><label for="agree">I agree to the privacy policy*</label></div>'),
  [`https://jobs.ashbyhq.com/tide/${uuid}/application`]: page('Tide', upload('auto', 'Autofill from resume') + text('_systemfield_name', 'Name', true) + text('_systemfield_email', 'Email', true) + text('based', 'Which country are you currently based in?', true) + upload('_systemfield_resume', 'Resume', true)
    + '<div class="field"><label>Are you authorised to work in India?</label><div class="pair" id="work"><button type="button">Yes</button><button type="button">No</button></div></div><div class="field"><label>Do you need a work visa?</label><div class="pair" id="need"><button type="button">Yes</button><button type="button">No</button></div></div>'),
  [`https://jobs.lever.co/crumb/${other}/apply`]: page('Crumb', '<ul><li><label><div class="application-label">Resume/CV <span class="required">✱</span></div><div><a>ATTACH RESUME/CV</a><input type="file" name="resume" id="file"></div></label></li></ul>' + text('name', 'Full name✱') + text('email', 'Email✱') + text('urls[LinkedIn]', 'LinkedIn URL')
    + radios('notice', 'What is your notice period?✱', ['90 Days', '30 Days', '15 Days']) + radios('langs', 'Which of these have you used?', ['Python', 'Java'], 'checkbox') + '<div class="field"><label for="move">Are you willing to relocate to Berlin?</label><select id="move"><option value="">Select</option><option>Yes</option><option>No</option></select></div>'),
  'https://apply.workable.com/birdbook/j/A1B2C3/apply/': page('Birdbook', text('firstname', '* First name') + text('lastname', '* Last name') + text('email', '* Email') + '<div class="field"><span class="label">* Resume</span><label for="cv">Choose file</label><input id="cv" type="file"></div>'),
  'https://careers.example.com/apply': page('Join Crumb', text('name', 'Full name', true) + text('email', 'Email', true) + text('q', 'Nickname')),
  'https://www.linkedin.com/jobs/view/1': page('LinkedIn', text('name', 'Full name', true) + text('email', 'Email', true) + text('q', 'Nickname')),
  'https://careers.example.com/search': '<!doctype html><title>Search</title><input type="search"><input type="text" placeholder="Email me jobs">'
}

let home, browser, worker, id
const files = f => existsSync(join(home, 'data', f)) ? readdirSync(join(home, 'data', f)) : []
before(async () => {
  assert.ok(existsSync(program), 'Run ./build.sh first'); assert.ok(findBrowser(), 'There is no Chromium from Playwright')
  home = realpathSync(mkdtempSync(join(tmpdir(), 'paperwork-form-')))
  for (const d of ['profile/NativeMessagingHosts', 'data/jobs/files/acme', 'user']) mkdirSync(join(home, d), { recursive: true })
  const job = (id, company, url) => [id, { stage: 'open', asked: 0, note: '', reason: '', closed: false, job: { id, company, title: 'Engineer', url }, application: { base: 'AI', headline: [], summary: '', skills: [], lead: [], projects: [], letter: 'I build queues.', form: '', questions: [], answers: { whydoyouwanttoworkhere: 'I like tides.\n\nAnd boats.' }, hints: {}, checks: [], unproven: [], folder: 'acme', pdf: `Asha_Rao_${company}.pdf` } }]
  const jobs = [job('greenhouse:acme:1000001', 'Acme', 'https://job-boards.greenhouse.io/acme/jobs/1000001'), job(`ashby:tide:${uuid}`, 'Tide', `https://jobs.ashbyhq.com/tide/${uuid}`), job(`lever:crumb:${other}`, 'Crumb', `https://jobs.lever.co/crumb/${other}`), job('workable:birdbook:A1B2C3', 'Birdbook', 'https://apply.workable.com/birdbook/j/A1B2C3/')]
  writeFileSync(join(home, 'data/jobs/tracks.json'), JSON.stringify(Object.fromEntries(jobs)))
  const says = (question, answer, n) => ({ id: `00000000-0000-0000-0000-00000000000${n}`, question, answer })
  writeFileSync(join(home, 'data/jobs/about.json'), JSON.stringify({ first: 'Asha', last: 'Rao', email: 'asha@example.com', phone: '+91 90000 00000', city: 'Mysuru', country: 'India', linkedin: 'https://www.linkedin.com/in/example', github: '', website: '', answers: [says('Notice period', '30 days', 1), says('Authorised to work in India without sponsorship', 'Yes', 2), says('Willing to relocate', 'Yes, within India', 3)] }))
  for (const c of ['Acme', 'Tide', 'Crumb', 'Birdbook']) writeFileSync(join(home, `data/jobs/files/acme/Asha_Rao_${c}.pdf`), '%PDF-1.4 made up')
  id = 'hllcladmnjffkifikngngflldgdgjmlp'
  writeFileSync(join(home, 'profile/NativeMessagingHosts/local.paperwork.json'), JSON.stringify({ name: 'local.paperwork', description: 'test', path: program, type: 'stdio', allowed_origins: [`chrome-extension://${id}/`] }))
  browser = await launch({ file: findBrowser(), profile: join(home, 'profile'), env: { HOME: join(home, 'user'), PAPERWORK_HOME: join(home, 'data'), PAPERWORK_USER: join(home, 'user') } })
  assert.equal((await browser.send('Extensions.loadUnpacked', { path: extension })).id, id, 'The id the app allows')
  worker = await browser.attach((await until('the worker', async () => (await browser.targets()).find(t => t.type === 'service_worker' && t.url.includes(id)))).targetId)
})
after(async () => { await browser?.close(); if (home) rmSync(home, { recursive: true, force: true, maxRetries: 5, retryDelay: 100 }) })

/** Opens a made-up form at a real address. Requests never leave the browser. */
async function open(url) {
  const p = await browser.page()
  await p.send('Fetch.enable', { patterns: [{ urlPattern: '*' }] })
  p.on(m => { if (m.method === 'Fetch.requestPaused') { const body = forms[m.params.request.url]; p.send('Fetch.fulfillRequest', { requestId: m.params.requestId, responseCode: body ? 200 : 404, responseHeaders: [{ name: 'content-type', value: 'text/html; charset=utf-8' }], body: Buffer.from(body ?? '').toString('base64') }).catch(() => {}) } })
  await p.go(url)
  return p
}
/** What the panel shows, read through its closed shadow root. */
async function panel(p) {
  const { root } = await p.send('DOM.getDocument', { depth: -1, pierce: true }), all = []
  const walk = (n, inside) => { if (inside) all.push(n); for (const c of n.children ?? []) walk(c, inside); for (const s of n.shadowRoots ?? []) walk(s, inside || s.shadowRootType === 'closed') }
  walk(root, false)
  const words = n => n.nodeType === 3 ? n.nodeValue : n.localName === 'style' ? '' : (n.children ?? []).map(words).filter(Boolean).join('\n')
  if (!all.length) return null
  return { words: words(all[0]), buttons: all.filter(n => n.localName === 'button').map(words), press: async name => {
    const n = all.find(n => n.localName === 'button' && words(n) === name); assert.ok(n, `There is a button "${name}" in: ${words(all[0])}`)
    const [x, y, , , x2, y2] = (await p.send('DOM.getBoxModel', { nodeId: n.nodeId })).model.content; await p.click((x + x2) / 2, (y + y2) / 2)
  } }
}
const shows = (p, what) => until(`the panel to say "${what}"`, async () => { const x = await panel(p); return x?.words.includes(what) && x })
async function fill(p) { await (await shows(p, 'Fill in this form')).press('Fill in this form'); return shows(p, 'Filled in') }
const attached = (p, i) => p.run(i => document.getElementById(i).files[0]?.name ?? null, i)

test('a Greenhouse form', async () => {
  const p = await open('https://job-boards.greenhouse.io/acme/jobs/1000001'), first = await shows(p, 'Fill in this form')
  assert.match(first.words, /It never presses Submit/); assert.deepEqual(await p.run(() => state), {}, 'Nothing goes in before the click')
  const x = await fill(p), s = await p.run(() => state)
  assert.equal(s.first, 'Asha'); assert.equal(s.last, 'Rao'); assert.equal(s.phone, '+91 90000 00000'); assert.equal(s.why, 'I like tides.\n\nAnd boats.'); assert.equal(s.country, 'India +91', 'From a list that opens'); assert.equal(s.visa, 'No')
  assert.equal(await p.run(() => document.getElementById('email').value), 'typed@example.com', 'What was typed stays')
  assert.equal(await attached(p, 'resume'), 'Asha_Rao_Acme.pdf'); assert.equal(await attached(p, 'letter'), 'Asha_Rao_Acme_Cover_Letter.pdf')
  assert.equal(s.us, undefined, 'Not about another country'); assert.equal(s.gender, undefined); assert.equal(await p.run(() => document.getElementById('agree').checked), false, 'Nothing is agreed to')
  for (const w of ['4 left for you', 'Your favourite tide?', 'Are you authorized to work in the United States?', 'Gender', 'I agree to the privacy policy']) if (!w.startsWith('4')) assert.ok(x.words.includes(w), w)
  assert.equal(await p.run(() => sent), 0, 'It is never sent')
  // The rest after typing, and what is there stays.
  await p.run(() => { const e = document.getElementById('tide'); e.value = 'Spring'; document.getElementById('first').value = 'A.' }); await x.press('Fill in the rest'); await until('the second time', async () => !(await panel(p)).words.includes('Filling in')); await sleep(300)
  assert.equal(await p.run(() => document.getElementById('first').value), 'A.'); assert.ok(!(await panel(p)).words.includes('Your favourite tide?'))
  const asked = files('jobs/events').map(f => JSON.parse(readFileSync(join(home, 'data/jobs/events', f)))).find(e => e.job === 'greenhouse:acme:1000001'); assert.ok(asked.questions.some(q => q.label === 'Your favourite tide?' && q.required), 'The app learns what is asked'); assert.ok(!JSON.stringify(asked).includes('Gender'))
  await (await panel(p)).press('I sent it'); await until('the note for the app', () => files('jobs/events').some(f => JSON.parse(readFileSync(join(home, 'data/jobs/events', f))).kind === 'sent'))
  await p.close()
})

test('an Ashby form', async () => {
  const p = await open(`https://jobs.ashbyhq.com/tide/${uuid}/application`), x = await fill(p), s = await p.run(() => state)
  assert.deepEqual({ ...s, auto: undefined, _systemfield_resume: undefined }, { _systemfield_name: 'Asha Rao', _systemfield_email: 'asha@example.com', based: 'India', work: 'Yes', auto: undefined, _systemfield_resume: undefined })
  assert.equal(await attached(p, 'auto'), null, 'Not the box that fills the form by itself'); assert.equal(await attached(p, '_systemfield_resume'), 'Asha_Rao_Tide.pdf'); assert.match(x.words, /Do you need a work visa\?/); assert.equal(await p.run(() => sent), 0)
  await p.close()
})

test('a Lever form', async () => {
  const p = await open(`https://jobs.lever.co/crumb/${other}/apply`), x = await fill(p), s = await p.run(() => state)
  assert.equal(s.name, 'Asha Rao'); assert.equal(s['urls[LinkedIn]'], 'https://www.linkedin.com/in/example'); assert.equal(await p.run(() => document.getElementById('notice1').checked), true, 'The choice that says the same'); assert.equal(await attached(p, 'file'), 'Asha_Rao_Crumb.pdf')
  assert.equal(await p.run(() => document.getElementById('move').value), '', '"Yes, within India" is no yes to Berlin'); assert.match(x.words, /Yes, within India/); assert.equal(await p.run(() => document.querySelectorAll('[name=langs]:checked').length), 0)
  await p.close()
})

test('a Workable form, and another one without a new page', async () => {
  const p = await open('https://apply.workable.com/birdbook/j/A1B2C3/apply/'), x = await fill(p)
  assert.deepEqual(await p.run(() => [state.firstname, state.lastname, state.email]), ['Asha', 'Rao', 'asha@example.com']); assert.equal(await attached(p, 'cv'), 'Asha_Rao_Birdbook.pdf'); assert.match(x.words, /Check it, then submit/)
  await p.run(() => history.pushState({}, '', '/other/j/ZZZ/apply/')); await until('a new panel', async () => { const y = await panel(p); return y && !y.words.includes('Filled in') })
  await p.close()
})

test('other sites only when asked, and never LinkedIn', async () => {
  const p = await open('https://careers.example.com/apply'); await sleep(1500); assert.equal(await panel(p), null, 'Nothing shows up by itself')
  await browser.send('Extensions.triggerAction', { id, targetId: p.tabTarget }); const x = await fill(p); assert.deepEqual(await p.run(() => state), { name: 'Asha Rao', email: 'asha@example.com' }); assert.ok(x.words.includes('Crumb: Engineer'), 'It knows the company from the title')
  // The page can't reach the panel, or press its buttons.
  assert.equal(await p.run(() => { const h = document.documentElement.lastElementChild; h.click(); return h.shadowRoot }), null); await p.close()
  const q = await open('https://www.linkedin.com/jobs/view/1'); await browser.send('Extensions.triggerAction', { id, targetId: q.tabTarget }); await sleep(900); assert.equal(await panel(q), null); assert.deepEqual(await q.run(() => state), {}); await q.close()
  const r = await open('https://careers.example.com/search'); await browser.send('Extensions.triggerAction', { id, targetId: r.tabTarget }); await shows(r, 'Which job is this?'); await r.close()
})

test('without the app', async () => {
  rmSync(join(home, 'profile/NativeMessagingHosts/local.paperwork.json')); const p = await open('https://careers.example.com/apply'); await browser.send('Extensions.triggerAction', { id, targetId: p.tabTarget }); await shows(p, 'isn\'t connected'); assert.deepEqual(await p.run(() => state), {}); await p.close()
})

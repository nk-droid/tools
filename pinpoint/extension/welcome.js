const $ = id => document.getElementById(id)
const names = { '⌃': 'Control', '⇧': 'Shift', '⌥': 'Option', '⌘': 'Command' }

function show(row, good, title, more) {
  row.className = good ? 'good' : 'warn'
  row.querySelector('use').setAttribute('href', good ? '#i-check' : '#i-alert')
  row.querySelector('span').textContent = title
  row.querySelector('small').textContent = more
  const b = row.querySelector('button')
  if (b) { b.hidden = good; b.onclick = () => chrome.tabs.create({ url: `chrome://extensions/?id=${chrome.runtime.id}` }) }
}

async function check() {
  const keys = (await chrome.commands.getAll())[0]?.shortcut ?? ''
  document.querySelector('.caps').replaceChildren(...(keys ? keys.includes('+') ? keys.split('+') : [...keys] : []).map(k => Object.assign(document.createElement('kbd'), { textContent: names[k] ?? k })))
  if (!keys) {
    $('press').textContent = 'Choose a shortcut'
    const b = Object.assign(document.createElement('button'), { className: 'main', textContent: 'Choose', onclick: () => chrome.tabs.create({ url: 'chrome://extensions/shortcuts' }) })
    document.querySelector('.caps').replaceChildren(b)
  }
  const r = await chrome.runtime.sendMessage({ t: 'helper', message: { op: 'hello' } }), h = r?.v
  if (h?.ok) show($('helper'), true, 'Pictures work', h.lineup ? 'The helper is connected, and Lineup is there too.' : 'The helper is connected.')
  else show($('helper'), false, 'Pictures need the helper', 'Run ./setup.sh in the pinpoint folder. Until then, notes are copied without pictures.')
  const files = await chrome.extension.isAllowedFileSchemeAccess()
  show($('files'), files, files ? 'File pages work' : 'For mocks opened from a file', files ? 'Pinpoint can note pages opened from this Mac.' : 'Switch on "Allow access to file URLs" in Pinpoint\'s settings.')
}
check()
addEventListener('focus', check)

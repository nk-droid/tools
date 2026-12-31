// Passes messages between a page and Paperwork on this Mac. Nothing goes anywhere else.
const byHand = ['linkedin.com', 'naukri.com', 'cutshort.io', 'instahyre.com', 'hirist.tech', 'hirist.com', 'iimjobs.com', 'foundit.in', 'wellfound.com']

chrome.runtime.onMessage.addListener((m, from, reply) => {
  if (from.id !== chrome.runtime.id || !from.tab || !['hello', 'fill', 'sent'].includes(m?.type)) return
  chrome.runtime.sendNativeMessage('local.paperwork', { ...m, url: from.url, title: from.tab.title ?? '' })
    .then(reply, () => reply({ ok: false, problem: 'Paperwork isn\'t connected. Open its Settings and press Connect' }))
  return true
})

// The button is for forms on other sites, such as a company's own.
chrome.action.onClicked.addListener(async tab => {
  const say = (text, title) => { chrome.action.setBadgeText({ tabId: tab.id, text }); chrome.action.setTitle({ tabId: tab.id, title }) }
  let host = ''
  try { host = new URL(tab.url).hostname } catch { /* a page without an address */ }
  if (byHand.some(h => host === h || host.endsWith('.' + h))) return say('no', 'This site doesn\'t allow helpers. Copy the answers from Paperwork')
  try {
    await chrome.scripting.executeScript({ target: { tabId: tab.id, allFrames: true }, files: ['form.js', 'panel.js'] })
    await chrome.tabs.sendMessage(tab.id, { type: 'show' })
  } catch { say('no', 'Paperwork can\'t work on this page') }
})

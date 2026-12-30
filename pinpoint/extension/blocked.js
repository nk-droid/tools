const why = location.search.slice(1), [title, more, button] = [document.querySelector('b'), document.querySelector('p'), document.querySelector('button')]
title.textContent = why === 'files' ? 'Turn on file pages first' : 'This page can\'t be noted'
more.textContent = {
  files: 'In Pinpoint\'s settings in Chrome, switch on "Allow access to file URLs".',
  closed: 'It is set up to keep everything else out, or it took too long to answer. Reload it and try once more.'
}[why] ?? 'Chrome keeps its own pages, the web store and pages that failed to load closed to extensions.'
button.hidden = why !== 'files'
button.onclick = () => chrome.tabs.create({ url: `chrome://extensions/?id=${chrome.runtime.id}` })

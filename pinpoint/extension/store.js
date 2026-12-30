// The notes, kept by Chrome on this Mac. Only the extension's own pages can read them.
let line = Promise.resolve()
/** One change at a time, so two tabs can't overwrite each other. */
const inTurn = f => (line = line.then(f, f))

export const read = async () => (await chrome.storage.local.get('notes')).notes ?? []
const write = notes => chrome.storage.local.set({ notes })

function pictures(mode, f) {
  return new Promise((ok, no) => {
    const r = indexedDB.open('pinpoint', 1)
    r.onupgradeneeded = () => r.result.createObjectStore('pictures')
    r.onerror = () => no(r.error)
    r.onsuccess = () => {
      const db = r.result, t = db.transaction('pictures', mode), out = f(t.objectStore('pictures'))
      t.oncomplete = () => { db.close(); ok(out) }
      t.onerror = t.onabort = () => { db.close(); no(t.error) }
    }
  })
}

export const add = (note, picture) => inTurn(async () => {
  if (picture) await pictures('readwrite', s => s.put(picture, note.id))
  await write([...await read(), { ...note, picture: !!picture }])
})
export const change = (id, more) => inTurn(async () => write((await read()).map(n => n.id === id ? { ...n, ...more } : n)))

/** Takes notes out, and keeps them until the next time so it can be undone. */
export const remove = ids => inTurn(async () => {
  const notes = await read(), out = notes.filter(n => ids.includes(n.id))
  if (!out.length) return
  const old = (await chrome.storage.local.get('removed')).removed ?? []
  await pictures('readwrite', s => { for (const r of old) s.delete(r.note.id) })
  await chrome.storage.local.set({ notes: notes.filter(n => !ids.includes(n.id)), removed: out.map(note => ({ note, at: notes.indexOf(note) })) })
})
export const undo = () => inTurn(async () => {
  const { removed = [] } = await chrome.storage.local.get('removed'), notes = await read()
  for (const r of removed) notes.splice(r.at, 0, r.note)
  await chrome.storage.local.set({ notes, removed: [] })
})

export async function pictureOf(ids) {
  const found = await pictures('readonly', s => ids.map(id => [id, s.get(id)]))
  return Object.fromEntries(found.map(([id, r]) => [id, r.result]).filter(([, p]) => p))
}

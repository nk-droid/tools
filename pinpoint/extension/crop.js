// Pictures: which part of the window to keep, what to cover, and how the spot is marked.
const clamp = (v, min, max) => Math.max(min, Math.min(max, v))

/** Enough of the page around the spot to recognise it, big enough to read, small enough to send. view: { w, h, ratio } of what can be seen. */
export function cropFor(spot, view) {
  const x1 = clamp(spot.x, 0, view.w), y1 = clamp(spot.y, 0, view.h), x2 = clamp(spot.x + spot.w, 0, view.w), y2 = clamp(spot.y + spot.h, 0, view.h)
  const w = Math.min(view.w, Math.max(640, x2 - x1 + 180)), h = Math.min(view.h, Math.max(420, y2 - y1 + 160))
  const x = clamp((x1 + x2 - w) / 2, 0, view.w - w), y = clamp((y1 + y2 - h) / 2, 0, view.h - h)
  const scale = Math.min(view.ratio, 1.5, 1568 / Math.max(w, h), Math.sqrt(1.2e6 / (w * h)))
  return { x, y, w, h, scale, mark: { x: (x1 - x) * scale, y: (y1 - y) * scale, w: (x2 - x1) * scale, h: (y2 - y1) * scale } }
}

/** A corner where the number doesn't hide the spot. */
export function badgeAt(mark, size, r) {
  const gap = r + 5, corners = [[mark.x - gap, mark.y - gap], [mark.x + mark.w + gap, mark.y - gap], [mark.x - gap, mark.y + mark.h + gap], [mark.x + mark.w + gap, mark.y + mark.h + gap]]
  const fits = ([x, y]) => x >= r + 2 && y >= r + 2 && x <= size.w - r - 2 && y <= size.h - r - 2
  return corners.find(fits)
    ?? [[mark.x - gap, mark.y + mark.h / 2], [mark.x + mark.w + gap, mark.y + mark.h / 2], [mark.x + mark.w / 2, mark.y - gap], [mark.x + mark.w / 2, mark.y + mark.h + gap]].find(fits)
    ?? [clamp(mark.x + gap, r + 2, size.w - r - 2), clamp(mark.y + gap, r + 2, size.h - r - 2)]
}

const base64 = async blob => {
  const b = new Uint8Array(await blob.arrayBuffer())
  let s = ''
  for (let i = 0; i < b.length; i += 32768) s += String.fromCharCode(...b.subarray(i, i + 32768))
  return btoa(s)
}
export const fromBase64 = (data, type) => new Blob([Uint8Array.from(atob(data), c => c.charCodeAt(0))], { type })

/** Cuts the spot out of a picture of the window. Typed text is covered with plain bars. */
export async function cut(image, spot, view, cover) {
  const moved = r => ({ ...r, x: r.x - view.x, y: r.y - view.y }), c = cropFor(moved(spot), view), px = image.width / view.w
  const canvas = new OffscreenCanvas(Math.round(c.w * c.scale), Math.round(c.h * c.scale)), g = canvas.getContext('2d')
  g.imageSmoothingQuality = 'high'
  g.drawImage(image, c.x * px, c.y * px, c.w * px, c.h * px, 0, 0, canvas.width, canvas.height)
  for (const f of cover.map(moved)) {
    const x = (f.x - c.x) * c.scale, y = (f.y - c.y) * c.scale, w = f.w * c.scale, h = f.h * c.scale
    // White comes first, so nothing shows through, whatever the page's own colours are.
    for (const color of f.frame ? ['#8a8a8a'] : ['#fff', ...f.colors]) {
      g.fillStyle = color
      g.fillRect(Math.floor(x), Math.floor(y), Math.ceil(x + w) - Math.floor(x), Math.ceil(y + h) - Math.floor(y))
    }
    if (f.frame) continue
    g.fillStyle = '#80808066'
    const bar = Math.min(8 * c.scale, h * .4)
    g.fillRect(x + Math.min(10 * c.scale, w * .1), y + (h - bar) / 2, w - Math.min(20 * c.scale, w * .2), bar)
  }
  return { data: await base64(await canvas.convertToBlob({ type: 'image/png' })), mark: c.mark }
}

/** Draws the outline and the note's number, visible on any colour. */
export async function drawMark({ data, mark }, n) {
  const image = await createImageBitmap(fromBase64(data, 'image/png')), canvas = new OffscreenCanvas(image.width, image.height), g = canvas.getContext('2d')
  g.drawImage(image, 0, 0)
  const pad = 4, x = mark.x - pad, y = mark.y - pad, w = mark.w + pad * 2, h = mark.h + pad * 2
  const l = clamp(x, 3, image.width), t = clamp(y, 3, image.height), box = [l, t, Math.min(x + w, image.width - 3) - l, Math.min(y + h, image.height - 3) - t, 5]
  for (const [width, color] of [[8, '#000000'], [6, '#ffffff'], [3.5, '#ff5a00']]) {
    g.lineWidth = width
    g.strokeStyle = color
    g.beginPath()
    g.roundRect(...box)
    g.stroke()
  }
  const r = 15, [bx, by] = badgeAt({ x, y, w, h }, { w: image.width, h: image.height }, r)
  for (const [size, color] of [[r + 3, '#000000'], [r + 2, '#ffffff'], [r, '#ff5a00']]) { g.beginPath(); g.arc(bx, by, size, 0, 7); g.fillStyle = color; g.fill() }
  g.fillStyle = '#000'
  g.font = `700 ${n > 99 ? 13 : 18}px -apple-system, system-ui, sans-serif`
  g.textAlign = 'center'
  g.textBaseline = 'middle'
  g.fillText(n, bx, by + 1)
  return base64(await canvas.convertToBlob({ type: 'image/webp', quality: .88 }))
}

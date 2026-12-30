// Just enough of a page to test names and selectors without a browser.
const part = /\[([\w-]+)="((?:[^"\\]|\\.)*)"\]|#((?:\\.|[\w-])+)|\.((?:\\.|[\w-])+)|:nth-of-type\((\d+)\)|^([a-z][\w-]*)/g
const plain = s => s.replace(/\\(.)/g, '$1')

function fits(el, simple) {
  let used = 0
  for (const m of simple.matchAll(part)) {
    used += m[0].length
    if (m[1] && el.getAttribute(m[1]) !== plain(m[2])) return false
    if (m[3] && el.id !== plain(m[3])) return false
    if (m[4] && !el.classList.includes(plain(m[4]))) return false
    if (m[5] && [...el.parentNode.children].filter(x => x.localName === el.localName).indexOf(el) + 1 !== +m[5]) return false
    if (m[6] && el.localName !== m[6]) return false
  }
  if (used !== simple.length) throw new Error('Not a selector this test knows: ' + simple)
  return true
}
function matches(el, steps) {
  const [last, ...rest] = [...steps].reverse()
  if (!fits(el, last)) return false
  if (!rest.length) return true
  if (rest[0] === '>') return !!el.parentElement && matches(el.parentElement, rest.slice(1).reverse())
  for (let up = el.parentElement; up; up = up.parentElement) if (matches(up, [...rest].reverse())) return true
  return false
}

class Node {
  constructor() { this.childNodes = []; this.parentNode = null }
  get children() { return this.childNodes.filter(n => n.nodeType === 1) }
  get parentElement() { return this.parentNode?.nodeType === 1 ? this.parentNode : null }
  get textContent() { return this.childNodes.map(n => n.data ?? n.textContent).join('') }
  getRootNode() { let n = this; while (n.parentNode) n = n.parentNode; return n }
  getElementsByTagName() { return this.children.flatMap(c => [c, ...c.getElementsByTagName()]) }
  querySelectorAll(s) { const any = s.split(/, (?![^[]*\])/).map(x => x.split(/ (?![^[]*\])/)); return this.getElementsByTagName().filter(e => any.some(steps => matches(e, steps))) }
  querySelector(s) { return this.querySelectorAll(s)[0] ?? null }
  add(...list) { for (const n of list) { const c = typeof n === 'string' ? { nodeType: 3, data: n } : n; c.parentNode = this; this.childNodes.push(c) } return this }
}
class Element extends Node {
  nodeType = 1
  isConnected = true
  constructor(name, attrs) { super(); this.localName = name; this.attrs = attrs; this.id = attrs.id ?? ''; this.classList = (attrs.class ?? '').split(' ').filter(Boolean); this.type = attrs.type; this.value = attrs.value }
  getAttribute(n) { return this.attrs[n] ?? null }
  checkVisibility() { return this.attrs.hidden === undefined }
  get isContentEditable() { return this.attrs.contenteditable !== undefined || this.parentElement?.isContentEditable || false }
}
export const el = (name, attrs = {}, ...inside) => new Element(name, attrs).add(...inside)
export const page = (...inside) => { const d = new Node(); d.nodeType = 9; return d.add(...inside) }
globalThis.CSS ??= { escape: s => s.replace(/^(\d)/, '\\3$1 ').replace(/[^\w\-\\ \u0080-\uffff]/g, '\\$&') }

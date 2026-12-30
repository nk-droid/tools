// Made-up pages to note. Runs as its own program inside a made-up project, so the helper can find that folder.
import { existsSync, readFileSync } from 'node:fs'
import { createServer } from 'node:http'

const react = process.env.PINPOINT_REACT
const css = `
:root{--bg:#f6f5f2;--card:#fff;--ink:#1d1d1f;--soft:#6e6e73;--line:#e4e2dc;--go:#1f6f4a;--on:#fff}
.dark{--bg:#101214;--card:#1a1d21;--ink:#f2f2f2;--soft:#9aa0a6;--line:#2b2f34;--go:#4fb286;--on:#06130c;color-scheme:dark}
*{box-sizing:border-box}body{margin:0;background:var(--bg);color:var(--ink);font:15px/1.5 -apple-system,system-ui,sans-serif}
header{position:sticky;top:0;z-index:9999;display:flex;align-items:center;gap:26px;padding:14px 32px;background:var(--card);border-bottom:1px solid var(--line)}
header b{font-size:18px}nav{display:flex;gap:18px;color:var(--soft)}nav a{color:inherit;text-decoration:none}
main{max-width:1040px;margin:28px auto;padding:0 32px;display:grid;grid-template-columns:1fr 320px;gap:24px;align-items:start}
.card{background:var(--card);border:1px solid var(--line);border-radius:14px;padding:20px}.line{display:flex;align-items:center;gap:14px;padding:12px 0;border-bottom:1px solid var(--line)}
.pic{width:56px;height:56px;border-radius:10px;background:linear-gradient(135deg,#d9b48a,#8a5a3c)}.line span{flex:1}.line small{display:block;color:var(--soft)}
h1{font-size:26px;margin:0 0 12px}h2{font-size:17px;margin:0 0 12px}.total{display:flex;justify-content:space-between;margin:12px 0}
.btn{appearance:none;border:0;border-radius:9px;padding:11px 16px;background:var(--go);color:var(--on);font-family:inherit;font-size:15px;font-weight:600;width:100%}
input,textarea,select{width:100%;padding:9px 11px;border:1px solid var(--line);border-radius:8px;background:var(--bg);color:var(--ink);font:inherit;margin:4px 0 10px}label{font-size:13px;color:var(--soft)}
`
const doc = (title, body, { dark, head = '', script = '' } = {}) => `<!doctype html><html${dark ? ' class="dark"' : ''}><head><meta charset="utf-8"><title>${title}</title><style>${css}</style>${head}</head><body>${body}${script && `<script>${script}</script>`}</body></html>`
const line = (name, more, price) => `<div class="line"><div class="pic"></div><span>${name}<small>${more}</small></span><b>${price}</b></div>`
const cart = `<header><b>Harbour Goods</b><nav><a href="/light">Shop</a><a href="/dark">Journal</a><a href="/second">Delivery</a></nav></header>
<main><section class="card"><h1>Your basket</h1>${line('Oak serving board', 'Large, oiled', '$48')}${line('Linen napkins', 'Set of four, sand', '$32')}${line('Stoneware jug', '1.2 litres', '$39')}</section>
<aside class="card" data-testid="summary"><h2>Summary</h2><div class="total"><span>Delivery</span><span>$6</span></div><div class="total"><b>Total</b><b id="sum">$125</b></div>
<label>Email<input name="email" value="private@example.test"></label><label>Password<input type="password" name="pw" value="hunter2secret"></label><label>Gift note<textarea placeholder="A few words" rows="2">typed words</textarea></label>
<button class="btn btn-primary">Check out</button></aside></main>`
const long = Array.from({ length: 40 }, (_, i) => `<p id="p${i}" class="para">Paragraph ${i + 1}. The tide table is posted at the harbour office each morning.</p>`).join('')

const pages = {
  '/light': () => doc('Your basket', cart),
  '/dark': () => doc('Your basket', cart, { dark: true }),
  // Fields that let the page behind them through, next to an empty one of each to compare with.
  '/clear': () => doc('See-through', `<main style="display:block"><section class="card" id="sign"><div contenteditable="true"><h1>typed heading</h1></div><h2>Sign in</h2>
    ${['a', 'b', 'c'].map(k => `<input class="${k}" id="${k}" value="hunter2 hunter2 hunter2"><input class="${k}" id="${k}0">`).join('')}<p>One</p><p>Two</p><p>Three</p><p>Four</p><p>Five</p></section></main>`, {
    head: '<style>#sign{background:rgb(20 60 90)}#sign *{color:#fff}#sign input{width:420px;height:34px;display:block;margin:0 0 6px;font:700 24px system-ui;border-color:#fff}#sign .a{background:rgba(255,255,255,.12)}#sign .b{background:oklch(0.8 0.1 200 / .25)}#sign .c{background:none}</style>' }),
  '/second': () => doc('Delivery', '<header><b>Harbour Goods</b></header><main><section class="card"><h1>Delivery</h1><p class="lead">We pack on weekdays before noon.</p></section></main>'),
  '/sandbox': () => doc('Sandbox', '<main><h1>Closed off</h1></main>'),
  '/csp': () => doc('Strict', '<main><section class="card"><h1>Strict page</h1><button class="btn">Send</button></section></main>'),
  '/sticky': () => doc('Long page', `<header><b>Harbour Goods</b></header><main style="display:block">${long}<div class="box" style="height:160px;overflow:auto;border:1px solid var(--line)">${long.replaceAll('id="p', 'id="q')}</div></main>`),
  '/shadow': () => doc('Shadow', '<main><div class="card"><shop-price></shop-price><closed-price></closed-price></div></main>', { script: `
    for (const [name, mode] of [['shop-price', 'open'], ['closed-price', 'closed']]) customElements.define(name, class extends HTMLElement {
      constructor() { super(); this.attachShadow({ mode }).innerHTML = '<style>.price{display:inline-block;margin:10px;padding:12px;font-size:20px}</style><div class="wrap"><span class="price" part="p">' + mode + ' price $48</span></div>' }
    })` }),
  '/frame': () => doc('With a frame', '<main style="display:block"><h1>Preview</h1><iframe id="preview" src="/inner" style="width:600px;height:260px;border:3px solid #999;padding:5px"></iframe></main>'),
  '/inner': () => doc('Inner', '<div style="padding:40px"><button class="btn inner-send" style="width:200px">Send inside</button><p><input value="inner typed"></p></div>'),
  '/keys': () => doc('Keys', cart, { script: `
    window.heard = []
    for (const t of ['keydown', 'keyup', 'keypress', 'click', 'mousedown', 'pointerdown', 'pointerup', 'pointermove']) { window.addEventListener(t, e => heard.push(t + (e.key ?? '')), true); document.addEventListener(t, e => heard.push('doc ' + t)) }
    document.addEventListener('keydown', e => { if (e.key.length === 1) e.preventDefault() })` }),
  // Holds on to the keyboard and closes when it loses it, as dialogs and menus of the usual libraries do.
  '/trap': () => doc('Trap', '<main><div class="card" id="box" tabindex="-1"><h1>Edit address</h1><input id="street" value="Quay 4"><button class="btn">Done</button></div></main>', { script: `
    window.pulled = 0
    const box = document.getElementById('box'), pull = () => { if (!box.contains(document.activeElement)) { pulled++; document.getElementById('street').focus() } }
    document.addEventListener('focusin', pull); setInterval(() => { if (document.activeElement === document.body) pull() }, 50); document.getElementById('street').focus()` }),
  '/menu': () => doc('Menu', `<header><b>Harbour Goods</b><button id="open" class="btn" style="width:auto">Account</button></header><main><div class="card"><p>Under the menu there is a paragraph that is long enough to be hit by the pointer.</p>
    <button class="btn hover" style="width:200px">Hover me</button><span class="tip" role="tooltip">Saved for later</span></div></main>`, {
    head: '<style>.menu{position:absolute;left:170px;top:58px;z-index:99999;background:var(--card);border:1px solid var(--line);border-radius:10px;padding:6px;box-shadow:0 8px 24px #0003}.menu div{padding:8px 30px 8px 12px}.hover:hover{background:#c0392b}.tip{opacity:0;pointer-events:none;margin-left:12px}.hover:hover+.tip{opacity:1}</style>',
    script: `const b = document.getElementById('open'); let m
      const close = () => { m?.remove(); m = null }
      b.onclick = () => { m = document.createElement('div'); m.className = 'menu'; m.setAttribute('role', 'menu'); m.innerHTML = '<div role="menuitem" class="item orders">Orders</div><div role="menuitem" class="item out">Sign out</div>'; document.body.append(m) }
      b.onblur = close; window.addEventListener('blur', close); window.addEventListener('pointerdown', e => { if (m && !m.contains(e.target) && e.target !== b) close() }, true)` }),
  '/dialog': () => doc('Dialog', '<main><button class="btn" id="open">Open</button><dialog id="d"><h2>Leave a tip</h2><button class="btn tip-go">Give</button></dialog></main>', { head: '<style>::backdrop{background:#0008 !important}*{zoom:1}</style>', script: 'document.getElementById("open").onclick = () => d.showModal()' }),
  // Everything on the page fights for the top and tries to restyle whatever is added.
  '/wars': () => doc('Wars', `${cart}<div style="position:fixed;right:20px;bottom:20px;z-index:2147483647;background:#c0392b;color:#fff;padding:14px">Chat with us</div>`, {
    head: '<style>*{color:#c0392b!important;font-family:Georgia!important}html>*{display:block!important;opacity:.4!important;transform:rotate(4deg)!important;border:6px solid red!important}pinpoint-notes{display:none!important}iframe{display:none!important}::backdrop{background:#000!important}</style>' }),
  '/react18': () => doc('React 18', '<div id="root"></div>', { head: '<script src="/node_modules/.vite/deps/react18.js"></script><script defer src="/src/App.jsx?v=18"></script>' }),
  '/react19': () => doc('React 19', '<div id="root"></div>', { head: '<script src="/node_modules/.vite/deps/react19.js"></script><script defer src="/src/App.jsx?v=19"></script>' })
}

/** React's own development files, wrapped so a page can load them. */
function bundle(version) {
  const files = { react: 'react', scheduler: 'scheduler', 'react-dom': 'react-dom', 'react-dom/client': 'react-dom-client', 'react/jsx-dev-runtime': 'react-jsx-dev-runtime' }
  const parts = Object.entries(files).map(([name, file]) => [name, `${react}/${version}/${file}.development.js`]).filter(([, f]) => existsSync(f))
  return `(() => { const process = { env: { NODE_ENV: 'development' } }, defs = {}, done = {}
  const require = n => { if (!done[n]) { done[n] = { exports: {} }; defs[n](done[n], done[n].exports, require, process) } return done[n].exports }
  ${parts.map(([n, f]) => `defs[${JSON.stringify(n)}] = (module, exports, require, process) => {${readFileSync(f, 'utf8')}\n}`).join('\n')}
  window.React = require('react'); window.jsxDEV = require('react/jsx-dev-runtime').jsxDEV; window.createRoot = require(defs['react-dom/client'] ? 'react-dom/client' : 'react-dom').createRoot })()`
}
/** What a build tool makes of JSX in development. */
const app = `const at = n => ({ fileName: ${JSON.stringify(process.cwd())} + '/src/App.jsx', lineNumber: n, columnNumber: 5 })
const Price = React.memo(function Price({ value }) {
  return jsxDEV('b', { className: 'price', children: '$' + value }, void 0, false, at(12), this)
})
const BuyButton = React.forwardRef(function BuyButton(props, ref) {
  return jsxDEV('button', { ref, className: 'btn css-1x2y3z', 'data-testid': 'buy', children: ['Buy for ', jsxDEV(Price, { value: 48 }, 'p', false, at(20), this)] }, void 0, true, at(19), this)
})
class ProductCard extends React.Component {
  render() { return jsxDEV('section', { className: 'card product', children: [jsxDEV('h1', { children: 'Oak board' }, 'h', false, at(31), this), jsxDEV(BuyButton, {}, 'b', false, at(32), this)] }, void 0, true, at(30), this) }
}
function ThemeProvider({ children }) { return children }
function ShopPage() { return jsxDEV('main', { children: jsxDEV(ProductCard, {}, void 0, false, at(41), this) }, void 0, false, at(40), this) }
createRoot(document.getElementById('root')).render(jsxDEV(ThemeProvider, { children: jsxDEV(ShopPage, {}, void 0, false, at(50), this) }, void 0, false, at(49), this))
`

const server = createServer((q, r) => {
  const path = new URL(q.url, 'http://x').pathname, js = path === '/src/App.jsx' ? app : /deps\/react1[89]\.js$/.test(path) && react ? bundle(path.slice(-5, -3)) : null
  if (path === '/sandbox') r.setHeader('content-security-policy', 'sandbox')
  if (path === '/csp') {
    r.setHeader('content-security-policy', "default-src 'none'; style-src 'sha256-none'; frame-src 'none'; require-trusted-types-for 'script'; trusted-types 'none'")
    r.setHeader('cross-origin-embedder-policy', 'require-corp')
    r.setHeader('cross-origin-opener-policy', 'same-origin')
    r.setHeader('permissions-policy', 'clipboard-write=(), clipboard-read=()')
    r.setHeader('x-frame-options', 'DENY')
  }
  r.setHeader('content-type', js ? 'text/javascript' : 'text/html; charset=utf-8')
  r.statusCode = js || pages[path] ? 200 : 404
  r.end(js ?? pages[path]?.() ?? 'Nothing here')
})
server.listen(0, '127.0.0.1', () => process.stdout.write(server.address().port + '\n'))
process.stdin.on('end', () => process.exit()).resume()

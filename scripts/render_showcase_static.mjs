// Adds /showcase-static/ to a built site: the showcase without its animations, for displays too weak
// for the live one (a Pi Zero W cannot run Chromium).
//
//   node scripts/render_showcase_static.mjs [site folder, default _site]
//
// Run it after `jekyll build`. It opens the built /showcase/ page in headless Chrome or Edge (set
// CHROME_PATH if it is not found) and writes:
//   index.html           a light page with the same slides as real text, and pictures cut to size;
//                        only the style rules in use, and a small script for the clock and rotation
//   img-*.png, img-*.jpg its pictures
//   slide-01.jpg, ...    every slide as a 1920x1080 picture, for image viewers
//   slides.sha256        the list of those, in `sha256sum -c` format
import { spawn } from 'node:child_process';
import { createHash } from 'node:crypto';
import { existsSync, mkdirSync, mkdtempSync, readFileSync, renameSync, rmSync, writeFileSync } from 'node:fs';
import { createServer } from 'node:http';
import { tmpdir } from 'node:os';
import { extname, join, resolve, sep } from 'node:path';

const SECONDS_PER_SLIDE = 12;
const site = resolve(process.argv[2] ?? '_site');
if (!existsSync(join(site, 'showcase', 'index.html'))) throw new Error(`No built showcase in ${site}. Run jekyll build first.`);
const browserPath = [
  process.env.CHROME_PATH,
  '/usr/bin/google-chrome',
  '/usr/bin/chromium',
  'C:/Program Files/Google/Chrome/Application/chrome.exe',
  'C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe',
].find((path) => path && existsSync(path));
if (!browserPath) throw new Error('No Chrome or Edge found. Set CHROME_PATH.');

const hash = (data) => createHash('sha256').update(data).digest('hex');
const sleep = (ms) => new Promise((done) => setTimeout(done, ms));

// Runs on the display, in old-style JavaScript for light browsers.
const CLIENT = `
(function () {
  var slides = document.querySelectorAll('.showcase-slide'), current = 0, ticks = 0;
  var clock = document.getElementById('showcase-clock'), date = document.getElementById('showcase-date');
  var build = document.querySelector('meta[name=showcase-build]').content;
  var days = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'];
  var months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  function two(n) { return (n < 10 ? '0' : '') + n; }
  function set(element, text) { if (element.textContent !== text) element.textContent = text; }
  function tick() {
    var now = new Date();
    set(clock, two(now.getHours()) + ':' + two(now.getMinutes()) + ':' + two(now.getSeconds()));
    set(date, days[now.getDay()] + ', ' + months[now.getMonth()] + ' ' + now.getDate() + ', ' + now.getFullYear());
    if (++ticks % ${SECONDS_PER_SLIDE} === 0) next(); // together with the clock: one drawing instead of two
    setTimeout(tick, 1010 - new Date().getMilliseconds());
  }
  function next() {
    slides[current].classList.remove('is-active');
    current = (current + 1) % slides.length;
    slides[current].classList.add('is-active');
  }
  // Reload only when the website really has a newer page, so a network failure never blanks the display.
  function check() {
    var request = new XMLHttpRequest();
    request.onload = function () {
      var text = request.responseText;
      if (request.status === 200 && text.indexOf('showcase-build') > 0 && text.indexOf(build) < 0) location.reload();
    };
    request.open('GET', location.pathname + '?t=' + new Date().getTime());
    request.send();
  }
  tick();
  setInterval(check, 30 * 60 * 1000);
})();
`;

// Runs in the headless browser, on the finished showcase page.
async function buildPage({ width, shownWidth }) {
  document.getElementById('hide-clock').remove(); // only for the photographs; this page has a live clock

  // Pictures: only as large as they appear on a 1080p screen.
  const images = [];
  const known = new Map();
  const slides = window.staticSlides;
  const resize = async (img) => {
    await img.decode();
    const [w, h] = [img.naturalWidth, img.naturalHeight];
    const style = getComputedStyle(img);
    const boxW = img.clientWidth - parseFloat(style.paddingLeft) - parseFloat(style.paddingRight);
    const boxH = img.clientHeight - parseFloat(style.paddingTop) - parseFloat(style.paddingBottom);
    const fit = style.objectFit === 'cover' ? Math.max : Math.min;
    const scale = Math.min(1, fit(boxW / w, boxH / h) * (shownWidth / width));
    const canvas = document.createElement('canvas');
    canvas.width = Math.max(1, Math.round(w * scale));
    canvas.height = Math.max(1, Math.round(h * scale));
    const context = canvas.getContext('2d');
    context.imageSmoothingQuality = 'high';
    context.drawImage(img, 0, 0, canvas.width, canvas.height);
    const { data } = context.getImageData(0, 0, canvas.width, canvas.height);
    let clear = false;
    for (let i = 3; i < data.length && !clear; i += 4) clear = data[i] < 255;
    const small = w * h < 40000; // the QR code stays sharp
    return clear || small ? canvas.toDataURL('image/png') : canvas.toDataURL('image/jpeg', 0.88);
  };
  const swap = async (img) => {
    const key = `${img.src} ${img.clientWidth}x${img.clientHeight}`;
    if (!known.has(key)) {
      try {
        const token = `@@picture${images.length}@@`;
        images.push({ token, data: await resize(img) });
        known.set(key, token);
      } catch {
        known.set(key, img.src); // from another website: linked as it is
      }
    }
    img.dataset.small = known.get(key);
  };
  for (const img of document.querySelectorAll('.showcase-header img, .showcase-footer img')) await swap(img);
  for (const slide of slides) {
    slides.forEach((other) => other.classList.toggle('is-active', other === slide));
    for (const img of slide.querySelectorAll('.showcase-slide-visual img')) await swap(img);
  }
  slides.forEach((slide, i) => slide.classList.toggle('is-active', i === 0));

  const body = document.body.cloneNode(true);
  body.querySelectorAll('script, i, .showcase-hero-bg').forEach((element) => element.remove());
  body.querySelectorAll('img').forEach((img) => {
    img.setAttribute('src', img.dataset.small);
    ['loading', 'data-small'].forEach((name) => img.removeAttribute(name));
  });
  body.querySelector('#showcase-clock').textContent = '';
  body.querySelector('#showcase-date').textContent = '';
  const walker = document.createTreeWalker(body, NodeFilter.SHOW_COMMENT | NodeFilter.SHOW_TEXT);
  const blank = [];
  while (walker.nextNode()) {
    const node = walker.currentNode;
    if (node.nodeType === Node.COMMENT_NODE) blank.push(node);
    else node.data = node.data.replace(/\s+/g, ' ');
  }
  blank.forEach((node) => node.remove());

  // Styles: the showcase's own rules, for this layout, without anything that moves, blurs or glows:
  // with the shadows and the large gradient a Pi Zero W took up to 20 seconds to draw a second of the clock.
  // Lengths become a share of the screen width, so the page keeps its proportions on every screen.
  const root = parseFloat(getComputedStyle(document.documentElement).fontSize);
  const inWidths = (css) => css.replace(/(-?\d*\.?\d+)(px|rem)\b/g, (_, n, unit) =>
    (Number(n) ? `${+(n * (unit === 'rem' ? root : 1) * 100 / width).toFixed(4)}vw` : '0'));
  const rules = [];
  const collect = (list) => {
    for (const rule of list) {
      if (rule instanceof CSSMediaRule) {
        if (matchMedia(rule.conditionText).matches) collect(rule.cssRules);
      } else if (rule instanceof CSSStyleRule && rule.selectorText.includes('showcase') && document.querySelector(rule.selectorText)) {
        for (const name of ['animation', 'transition', 'filter', 'box-shadow', 'text-shadow']) rule.style.removeProperty(name);
        if (rule.style.length) rules.push(inWidths(rule.cssText));
      }
    }
  };
  for (const sheet of document.styleSheets) {
    try { collect(sheet.cssRules); } catch { /* a font from another website */ }
  }
  const reset = 'body { line-height: 1.5; }\nh1, h2, p { margin: 0; padding: 0; font-size: 100%; font-weight: 400; }\nimg { max-width: 100%; }\n';
  const [open] = body.outerHTML.match(/^<body[^>]*>/);
  return { css: reset + rules.join('\n'), images, body: open + body.innerHTML.trim() };
}

const TYPES = { '.html': 'text/html', '.css': 'text/css', '.js': 'text/javascript', '.svg': 'image/svg+xml',
  '.png': 'image/png', '.jpg': 'image/jpeg', '.jpeg': 'image/jpeg', '.webp': 'image/webp', '.woff2': 'font/woff2' };
const server = createServer((request, response) => {
  try {
    let path = resolve(site, `.${decodeURIComponent(new URL(request.url, 'http://localhost').pathname)}`);
    if (path !== site && !path.startsWith(site + sep)) throw new Error('outside the site');
    if (!extname(path)) path = join(path, 'index.html');
    const body = readFileSync(path);
    response.writeHead(200, { 'Content-Type': TYPES[extname(path).toLowerCase()] ?? 'application/octet-stream' }).end(body);
  } catch {
    response.writeHead(404).end();
  }
});
await new Promise((done) => server.listen(0, '127.0.0.1', done));

const profile = mkdtempSync(join(tmpdir(), 'showcase-static-'));
const browser = spawn(browserPath, ['--headless=new', '--remote-debugging-port=0', `--user-data-dir=${profile}`,
  '--no-first-run', '--hide-scrollbars', 'about:blank'], { stdio: 'ignore' });
const exited = new Promise((done) => browser.once('exit', done));
browser.once('error', () => {});
let socket;

try {
  let port;
  for (let i = 0; i < 150 && !port; i++) {
    try { port = readFileSync(join(profile, 'DevToolsActivePort'), 'utf8').split('\n')[0]; } catch { await sleep(200); }
  }
  if (!port) throw new Error('The browser did not start.');
  const target = (await (await fetch(`http://127.0.0.1:${port}/json`)).json()).find((t) => t.type === 'page');
  socket = new WebSocket(target.webSocketDebuggerUrl);
  await new Promise((done, fail) => { socket.onopen = done; socket.onerror = fail; });

  let id = 0;
  const waiting = new Map();
  socket.onmessage = ({ data }) => {
    const message = JSON.parse(data);
    const call = waiting.get(message.id);
    if (!call) return;
    waiting.delete(message.id);
    message.error ? call.fail(new Error(message.error.message)) : call.done(message.result);
  };
  const send = (method, params = {}) => new Promise((done, fail) => {
    waiting.set(++id, { done, fail });
    socket.send(JSON.stringify({ id, method, params }));
  });
  const run = async (expression) => {
    const { result, exceptionDetails } = await send('Runtime.evaluate', { expression, awaitPromise: true, returnByValue: true });
    if (exceptionDetails) throw new Error(exceptionDetails.exception?.description ?? exceptionDetails.text);
    return result.value;
  };

  // The proportions of a 2560x1440 screen, shrunk to 1920x1080 like on the hallway displays.
  await send('Emulation.setDeviceMetricsOverride', { width: 2560, height: 1440, deviceScaleFactor: 0.75, mobile: false });
  // Without motion the slides appear at once and the logos do not zoom.
  await send('Emulation.setEmulatedMedia', { features: [{ name: 'prefers-reduced-motion', value: 'reduce' }] });
  // Keep the order of the website: the showcase shuffles with Math.random, and 0.999... leaves it as is.
  await send('Page.addScriptToEvaluateOnNewDocument', { source: 'Math.random = () => 1 - Number.EPSILON;' });
  await send('Page.enable');
  await send('Page.navigate', { url: `http://127.0.0.1:${server.address().port}/showcase/` });
  for (let i = 0; !(await run(`document.readyState === 'complete' && !!document.querySelector('.showcase-slide')`)); i++) {
    if (i > 150) throw new Error('The showcase did not finish loading.');
    await sleep(200);
  }

  const count = await run(`(async () => {
    document.dispatchEvent(new KeyboardEvent('keydown', { key: 'p', bubbles: true })); // pause the rotation
    const style = document.createElement('style');
    style.id = 'hide-clock';
    style.textContent = '#showcase-clock, #showcase-date { visibility: hidden !important; }'; // would be frozen
    document.head.append(style);
    document.querySelectorAll('img').forEach((img) => { img.loading = 'eager'; });
    await document.fonts.ready;
    window.staticSlides = [...document.querySelectorAll('.showcase-slider > .showcase-slide')];
    return window.staticSlides.length;
  })()`);
  if (!count) throw new Error('The showcase has no slides.');

  const slides = [];
  for (let n = 0; n < count; n++) {
    await run(`(async () => {
      window.staticSlides.forEach((slide, i) => slide.classList.toggle('is-active', i === ${n}));
      const slide = window.staticSlides[${n}];
      const pictures = Promise.all([...slide.querySelectorAll('img')].map((img) => img.decode().catch(() => {})));
      await Promise.race([pictures, new Promise((done) => setTimeout(done, 15000))]);
    })()`);
    await sleep(1500); // the change of slides fades
    const { data } = await send('Page.captureScreenshot', { format: 'jpeg', quality: 90 });
    slides.push({ picture: Buffer.from(data, 'base64'), file: `slide-${String(n + 1).padStart(2, '0')}.jpg` });
  }

  const page = await run(`(${buildPage})(${JSON.stringify({ width: 2560, shownWidth: 1920 })})`);
  if (!page.css.includes('.showcase-title')) throw new Error('The showcase styles were not found.');

  // Written only once everything is ready, so a failure never leaves half a page behind.
  const partial = join(site, 'showcase-static.partial');
  rmSync(partial, { recursive: true, force: true });
  mkdirSync(partial, { recursive: true });
  let body = page.body;
  page.images.forEach(({ token, data }) => {
    const [, type, base64] = data.match(/^data:image\/(png|jpeg);base64,(.+)$/s);
    const bytes = Buffer.from(base64, 'base64');
    const file = `img-${hash(bytes).slice(0, 12)}.${type === 'png' ? 'png' : 'jpg'}`;
    writeFileSync(join(partial, file), bytes);
    body = body.replaceAll(token, file);
  });
  const build = hash(body + page.css + CLIENT).slice(0, 12);
  writeFileSync(join(partial, 'index.html'), `<!DOCTYPE html>
<html lang="en" class="showcase-html has-showcase-js">
<head>
<meta charset="utf-8">
<title>PFCL Showcase</title>
<meta name="robots" content="noindex">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="showcase-build" content="${build}">
<link rel="stylesheet" href="https://fonts.googleapis.com/css?family=Montserrat&amp;display=swap">
<style>
${page.css}
.showcase-slide { display: none !important; }
.showcase-slide.is-active { display: flex !important; }
.showcase-visual-img { transform: none !important; }
.showcase-hero-scrim { background: #000a19 !important; }
</style>
</head>
${body}
<script>
${CLIENT.trim()}
</script>
</body>
</html>
`);
  slides.forEach(({ picture, file }) => writeFileSync(join(partial, file), picture));
  writeFileSync(join(partial, 'slides.sha256'), slides.map(({ picture, file }) => `${hash(picture)}  ${file}\n`).join(''));
  const folder = join(site, 'showcase-static');
  rmSync(folder, { recursive: true, force: true });
  renameSync(partial, folder);
  console.log(`Wrote ${count} static slides to ${folder}`);
  await send('Browser.close').catch(() => {});
} finally {
  socket?.close();
  server.close();
  await Promise.race([exited, sleep(5000)]);
  if (browser.exitCode === null) browser.kill();
  try { rmSync(profile, { recursive: true, force: true, maxRetries: 10, retryDelay: 300 }); } catch { /* a temporary folder */ }
}

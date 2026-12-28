// Adds /showcase-still/ to a built site: every showcase slide as a 1920x1080 picture, for displays
// too weak for the live showcase (a Pi Zero W cannot run Chromium).
//
//   node scripts/render_showcase_still.mjs [site folder, default _site]
//
// Run it after `jekyll build`. It photographs the built /showcase/ page in headless Chrome or Edge
// (set CHROME_PATH if it is not found) and writes, without any JavaScript in the result:
//   index.html, 2.html, ...  one full-screen picture each, moving on to the next by itself
//   slide-01.jpg, ...        the pictures
//   slides.sha256            the list of pictures, in `sha256sum -c` format, for image viewers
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

const sleep = (ms) => new Promise((done) => setTimeout(done, ms));
const escapeHtml = (text) => text.replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' })[c]);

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

const profile = mkdtempSync(join(tmpdir(), 'showcase-still-'));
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
    style.textContent = '#showcase-clock, #showcase-date { visibility: hidden !important; }'; // would be frozen
    document.head.append(style);
    document.querySelectorAll('img').forEach((img) => { img.loading = 'eager'; });
    await document.fonts.ready;
    window.stillSlides = [...document.querySelectorAll('.showcase-slider > .showcase-slide')];
    return window.stillSlides.length;
  })()`);
  if (!count) throw new Error('The showcase has no slides.');

  const slides = [];
  for (let n = 0; n < count; n++) {
    const title = await run(`(async () => {
      window.stillSlides.forEach((slide, i) => slide.classList.toggle('is-active', i === ${n}));
      const slide = window.stillSlides[${n}];
      const pictures = Promise.all([...slide.querySelectorAll('img')].map((img) => img.decode().catch(() => {})));
      await Promise.race([pictures, new Promise((done) => setTimeout(done, 15000))]);
      return slide.querySelector('.showcase-title').textContent.replace(/\\s+/g, ' ').trim();
    })()`);
    await sleep(1500); // the change of slides fades
    const { data } = await send('Page.captureScreenshot', { format: 'jpeg', quality: 90 });
    slides.push({ title, picture: Buffer.from(data, 'base64'), file: `slide-${String(n + 1).padStart(2, '0')}.jpg` });
  }

  // Written only once every slide is ready, so a failure never leaves half a page behind.
  const partial = join(site, 'showcase-still.partial');
  rmSync(partial, { recursive: true, force: true });
  mkdirSync(partial, { recursive: true });
  const pageName = (n) => (n === 0 ? 'index.html' : `${n + 1}.html`);
  slides.forEach(({ title, picture, file }, n) => {
    const version = createHash('sha256').update(picture).digest('hex').slice(0, 12);
    writeFileSync(join(partial, file), picture);
    writeFileSync(join(partial, pageName(n)), `<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<title>${escapeHtml(title)} | PFCL Showcase</title>
<meta name="robots" content="noindex">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta http-equiv="refresh" content="${SECONDS_PER_SLIDE}; url=${pageName((n + 1) % slides.length)}">
<style>
html, body { height: 100%; margin: 0; background: #00040f; overflow: hidden; }
img { display: block; width: 100%; height: 100%; object-fit: contain; }
</style>
</head>
<body><img src="${file}?v=${version}" width="1920" height="1080" alt="${escapeHtml(title)}"></body>
</html>
`);
  });
  writeFileSync(join(partial, 'slides.sha256'),
    slides.map(({ picture, file }) => `${createHash('sha256').update(picture).digest('hex')}  ${file}\n`).join(''));
  const folder = join(site, 'showcase-still');
  rmSync(folder, { recursive: true, force: true });
  renameSync(partial, folder);
  console.log(`Wrote ${count} still slides to ${folder}`);
  await send('Browser.close').catch(() => {});
} finally {
  socket?.close();
  server.close();
  await Promise.race([exited, sleep(5000)]);
  if (browser.exitCode === null) browser.kill();
  try { rmSync(profile, { recursive: true, force: true, maxRetries: 10, retryDelay: 300 }); } catch { /* a temporary folder */ }
}

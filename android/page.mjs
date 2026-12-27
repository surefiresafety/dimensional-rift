// Turns the browser game into the page inside the app: a whole document, with its fonts beside it.
import { existsSync, readFileSync, writeFileSync, copyFileSync, mkdirSync } from 'node:fs';
const out = process.argv[2], here = new URL('.', import.meta.url).pathname; let page = readFileSync(here + '../web3d/rift3d.html', 'utf8');
const link = /<link rel="stylesheet" href="https:\/\/fonts\.googleapis\.com[^>]*>/; if (!link.test(page)) throw new Error('The fonts link has moved: update android/page.mjs');
page = page.replace(link, `<style>@font-face{font-family:Bangers;src:url(fonts/bangers.woff2) format('woff2')}@font-face{font-family:Rubik;font-weight:300 900;src:url(fonts/rubik.woff2) format('woff2')}</style>`);
// Rooms between houses need android/online.json: {"url": "https://….supabase.co", "key": "sb_publishable_…"}. Without it the app has same-Wi-Fi rooms only.
let online = ''; if (existsSync(here + 'online.json')) { const { url, key } = JSON.parse(readFileSync(here + 'online.json', 'utf8')); if (!/^https:\/\/[a-z0-9]+\.supabase\.co$/.test(url) || !/^sb_publishable_[\w-]+$/.test(key)) throw new Error('online.json needs a Supabase address and a publishable key, never a secret one'); online = `<script>window.RIFT_ONLINE=${JSON.stringify({ url, key })}</script>\n`; }
mkdirSync(out + '/fonts', { recursive: true }); for (const f of ['bangers', 'rubik']) copyFileSync(`${here}fonts/${f}.woff2`, `${out}/fonts/${f}.woff2`);
writeFileSync(out + '/index.html', `<!doctype html>\n<html lang="en">\n<head>\n<meta charset="utf-8">\n<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover, user-scalable=no">\n${online}${page}\n</body>\n</html>\n`);

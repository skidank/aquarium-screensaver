// Headless emulator check: loads bench.html from the preview server for each zip,
// prints {fps, gapMs, errors} as JSON and saves a screenshot to <shotDir>/<zip>.png.
// Uses the fish3d pipeline's Playwright (npm install in tools/fish3d) and Chrome.
// usage: node bench.mjs <port> <warm s> <secs> <shotDir> <zip>...
import { createRequire } from "module";
const require = createRequire(new URL("../fish3d/package.json", import.meta.url));
const { chromium } = require("playwright");
const [port, warm, secs, shots, ...zips] = process.argv.slice(2);
const b = await chromium.launch({ channel: "chrome", headless: true, args: ["--enable-gpu", "--ignore-gpu-blocklist"] });
let failed = false;
for (const z of zips) {
  const p = await b.newPage();
  await p.goto(`http://127.0.0.1:${port}/bench.html?zip=${z}&warm=${warm}&secs=${secs}`);
  await p.waitForFunction(() => window.result !== undefined, null, { timeout: 300000 });
  const r = await p.evaluate(() => window.result);
  await p.screenshot({ path: `${shots}/${z.replace(/\W/g, "_")}.png` });
  console.log(JSON.stringify(r));
  if (r.error || (r.errors && r.errors.length)) failed = true;
  await p.close();
}
await b.close();
process.exit(failed ? 1 : 0);

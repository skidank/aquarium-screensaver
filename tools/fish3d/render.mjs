// Render the frames for one fish's sprite sheet, in sheet order (yaw-major): for
// each yaw view from -90 (tail toward the camera) through 0 (right profile) to 90
// (head-on), every YAW_STEP degrees, one full swim cycle of FRAMES frames. The
// other half of the circle is these views mirrored (the engine flips them), so
// the lighting must be left-right symmetric (index.html). Turns aren't baked;
// the screensaver turns a fish by walking through the views.
// usage: node render.mjs <outDir> <query> <frames> [yawStep=15]
import { chromium } from "playwright";
import fs from "fs";
const [out, query, FRAMES, STEP] = [process.argv[2], process.argv[3] || "", +(process.argv[4] || 8), +(process.argv[5] || 15)];
if (!(STEP > 0) || 180 % STEP !== 0) throw new Error(`yaw step ${STEP} must divide 180 (views run -90..90 inclusive)`);
if (!(FRAMES >= 2) || FRAMES % 2 !== 0) throw new Error(`${FRAMES} frames: must be even (mirrored views are half a cycle on)`);
const YAW0 = -90, YAWS = 180 / STEP + 1;
fs.mkdirSync(out, { recursive: true });
const plan = [];
for (let r = 0; r < YAWS; r++)
  for (let f = 0; f < FRAMES; f++)
    plan.push([YAW0 + r * STEP, f / FRAMES, 0, 0]);   // yaw, phase, bend=0, swing=0
const b = await chromium.launch({ channel: "chrome" });
const p = await b.newPage();
p.on("pageerror", (e) => console.log("pageerror", e.message));
await p.goto("http://127.0.0.1:8770/index.html?" + query);
await p.waitForFunction(() => window.ready === true, null, { timeout: 30000 });
for (let i = 0; i < plan.length; i++) {
  const url = await p.evaluate((a) => window.renderFrame(...a), plan[i]);
  fs.writeFileSync(`${out}/s${String(i).padStart(3, "0")}.png`, Buffer.from(url.split(",")[1], "base64"));
}
fs.writeFileSync(`${out}/plan.json`, JSON.stringify({ yaws: YAWS, frames: FRAMES, yawStep: STEP, yaw0: YAW0, mirror: true }));
await b.close();

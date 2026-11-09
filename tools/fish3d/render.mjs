// Render the frames for one fish's sprite sheet, in sheet order:
//   swim cycle facing right (SWIM frames), swim cycle facing left (SWIM frames),
//   then a continuous turn from right profile through head-on to left profile
//   and one from left back to right (TURN frames each, eased, with the swim wave
//   running one full cycle through it, the body bent into a C - head leading -
//   and swinging toward the camera; BEATS whole tail beats, so the beat keeps
//   its cruising rate through the turn). The two turns are separate renders because
//   playing one backwards would make the tail lead.
// usage: node render.mjs <outDir> <query> <swimFrames> <turnFrames> [beats]
import { chromium } from "playwright";
import fs from "fs";
const [out, query, SWIM, TURN, BEATS] = [process.argv[2], process.argv[3] || "", +(process.argv[4] || 12), +(process.argv[5] || 40), +(process.argv[6] || 1)];
fs.mkdirSync(out, { recursive: true });
const plan = [];
for (let f = 0; f < SWIM; f++) plan.push([0, f / SWIM]);
for (let f = 0; f < SWIM; f++) plan.push([180, f / SWIM]);
for (const dir of [1, -1]) {                  // right->left, then left->right
  for (let i = 0; i < TURN; i++) {
    const u = i / (TURN - 1);
    const mid = Math.sin(Math.PI * u);        // 0 at both ends, 1 head-on
    const yaw = 180 * (1 - Math.cos(Math.PI * u)) / 2;
    plan.push([dir > 0 ? yaw : 180 - yaw, u * BEATS, 35 * mid * dir, 0.12 * mid]);
  }
}
const b = await chromium.launch({ channel: "chrome" });
const p = await b.newPage();
p.on("pageerror", (e) => console.log("pageerror", e.message));
await p.goto("http://127.0.0.1:8770/index.html?" + query);
await p.waitForFunction(() => window.ready === true, null, { timeout: 30000 });
for (let i = 0; i < plan.length; i++) {
  const url = await p.evaluate((a) => window.renderFrame(...a), plan[i]);
  fs.writeFileSync(`${out}/s${String(i).padStart(3, "0")}.png`, Buffer.from(url.split(",")[1], "base64"));
}
fs.writeFileSync(`${out}/plan.json`, JSON.stringify({ swim: SWIM, turn: TURN }));
await b.close();

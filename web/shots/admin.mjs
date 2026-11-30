// Pictures of the companion server's status page (GET /admin, ADR server-0001) in a real
// browser, with invented people and devices. tools/ci/admin_shots.py starts the server
// and a stand-in media server, signs the devices in, then runs this:
//   node web/shots/admin.mjs SERVER_URL ADMIN_KEY OUT_DIR
import { chromium } from "playwright";

const [server, key, out] = process.argv.slice(2);
const browser = await chromium.launch();
try {
  for (const [name, options] of [
    ["computer", { viewport: { width: 1280, height: 900 }, colorScheme: "light" }],
    ["computer-dark", { viewport: { width: 1280, height: 900 }, colorScheme: "dark" }],
    ["phone", { viewport: { width: 412, height: 892 }, deviceScaleFactor: 2, colorScheme: "light" }],
  ]) {
    const page = await browser.newPage(options);
    await page.goto(`${server}/admin`);
    await page.locator("#key").waitFor();
    if (name === "computer") await page.screenshot({ path: `${out}/admin-01-locked.png` });
    await page.locator("#key").fill(key);
    await page.getByRole("button", { name: "Open" }).click();
    await page.locator("#devices tr").first().waitFor();
    await page.screenshot({ path: `${out}/admin-02-${name}.png`, fullPage: true });
    await page.close();
  }
} finally {
  await browser.close();
}

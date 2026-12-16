// Run workspace.ps1 with a temporary output directory first. Requires playwright-core and Chrome.
const { chromium } = require("playwright-core"),
  assert = require("node:assert/strict"),
  path = require("node:path");
const dir = process.argv[2];
const scripts = [
  {
    Name: "02-Get-PasswordsExpiring.ps1",
    Category: "Active Directory",
    Synopsis: "Accounts approaching expiration",
    Example: "Days=14",
  },
  {
    Name: "40-Get-ExpiringCredentials.ps1",
    Category: "Entra ID",
    Synopsis: "Review cloud identities",
    Example: "",
  },
];
(async () => {
  const browser = await chromium.launch({ channel: "chrome" });
  try {
    const p = await browser.newPage({ viewport: { width: 1360, height: 800 } });
    p.setDefaultTimeout(3500);
    let role = "admin",
      runs = [],
      errors = [],
      requests = [];
    p.on("pageerror", (e) => errors.push(e.message));
    await p.route("**/*", (route) => {
      const req = route.request(),
        url = new URL(req.url()),
        name = url.pathname;
      requests.push(name);
      if (name.startsWith("/ui/"))
        return route.fulfill({ path: path.resolve("app/web" + name) });
      if (name === "/catalog") return route.fulfill({ json: { scripts } });
      if (name === "/dashboard/widgets")
        return route.fulfill({ json: { html: "No alerts" } });
      if (name === "/run") {
        runs.push(req.postData());
        return route.fulfill({
          json: {
            ok: true,
            rows: [
              { Name: "Taylor", Days: -3 },
              { Name: "Morgan", Days: -5 },
            ],
          },
        });
      }
      return route.fulfill({
        path: path.join(dir, role + (name === "/" ? "-library" : "") + ".html"),
      });
    });
    const go = (s) => p.goto("https://example.test" + s);
    const shot = async (name) => {
      if (process.env.PSC_SHOTS)
        await p.screenshot({ path: "docs/images/workspace-" + name + ".png" });
    };
    // The upload handler must work even when catalog loading is stalled.
    let release;
    const stalled = new Promise(resolve => { release = resolve; });
    await p.route("**/catalog", async route => {
      await stalled;
      await route.fulfill({ json: { scripts } });
    }, { times: 1 });
    await p.route("**/upload", route => route.fulfill({ status: 400, body: "Test rejection" }));
    await go("/");
    await p.setInputFiles("#upload input", {
      name: scripts[0].Name, mimeType: "text/plain", buffer: Buffer.from("# synthetic"),
    });
    p.once("dialog", dialog => dialog.accept());
    await p.click("#upload button");
    await p.getByText("Test rejection").waitFor();
    assert.equal(new URL(p.url()).search, "");
    release();
    await p.waitForSelector(".entry");
    assert.equal(runs.length, 0);
    if (process.env.PSC_SHOTS) {
      role = "before";
      await go("/dashboard");
      await shot("before");
      role = "admin";
    }
    await go("/dashboard");
    await p.waitForSelector("#available strong");
    assert.equal(await p.textContent("#available strong"), "2");
    await shot("after");
    await p.click("#menuToggle");
    await p.reload();
    assert(await p.locator("body.rail").count());
    await p.click("#menuToggle");
    await p.keyboard.press("Control+k");
    await p.keyboard.press("Control+k");
    await p.fill("#searchBox input", "approaching");
    await p.keyboard.press("Enter");
    await p.waitForSelector("#execute");
    assert.equal(runs.length, 0);
    await p.fill("#fields input", "7");
    await p.click("#execute");
    await p.waitForSelector("#results tbody td");
    assert(runs[0].includes("p_Days"));
    await p.click("#results th:nth-child(2) button");
    assert.equal(
      await p.locator("#results td").first().textContent(),
      "Morgan",
    );
    await shot("runner");
    await p.fill("#filter", "Taylor");
    assert.equal(await p.textContent("#count"), "1 of 2 rows");
    await p.selectOption("#density", "comfortable");
    const download = p.waitForEvent("download");
    await p.click("#csv");
    const csv = require("node:fs").readFileSync(
      await (await download).path(),
      "utf8",
    );
    assert(csv.includes('"-3"'));
    assert(csv.includes("Taylor") && !csv.includes("Morgan"));
    await go("/?script=" + scripts[0].Name + "&params=Days=4");
    await p.waitForSelector("#execute");
    assert.equal(runs.length, 1);
    await p.fill("#params", " =4");
    await p.click("#execute");
    await p.getByText("Use Key=Value for each parameter.").waitFor();
    await p.fill("#params", "Days=4; ");
    await p.click("#execute");
    await p.waitForSelector("#results tbody td");
    assert.equal(runs.length, 2);
    assert.equal(await p.inputValue("#density"), "comfortable");
    assert(runs[1].includes("p_Days"));
    await p.route("**/run", route => route.fulfill({
      json: { ok: true, rows: [null, "Done", { Name: "Taylor" }] },
    }), { times: 1 });
    await go("/?script=" + scripts[1].Name);
    await p.getByText("Done", { exact: true }).waitFor();
    let finishMail;
    const mailGate = new Promise(resolve => { finishMail = resolve; });
    await p.route("**/email-results", async route => {
      await mailGate;
      await route.fulfill({ json: { ok: true } });
    });
    await p.fill("#to", "test@example.test");
    p.once("dialog", dialog => dialog.accept());
    const mail = p.waitForRequest("**/email-results");
    await p.click("#send");
    assert((await mail).postData().includes('{"Value":"Done","Name":""}'));
    await p.click("#execute");
    await p.getByText("Morgan", { exact: true }).waitFor();
    await p.fill("#filter", "absent");
    const finished = p.waitForEvent("requestfinished", r => r.url().endsWith("/email-results"));
    finishMail();
    await finished;
    await p.evaluate(() => new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve))));
    assert(await p.isDisabled("#send"));
    assert.equal(await p.textContent("#sent"), "");
    await go("/?script=" + scripts[1].Name + "&other=x");
    await p.waitForSelector("#execute");
    await go("/?script=Unknown");
    await p.waitForSelector(".entry");
    assert.equal(runs.length, 3);
    await p.click(".entry:first-child button");
    await go("/dashboard");
    await p.waitForSelector("#favorites a");
    role = "helpdesk";
    await go("/");
    await p.waitForSelector(".entry");
    assert.equal(await p.locator("#upload").count(), 0);
    await p.click("#themeBtn");
    await p.setViewportSize({ width: 375, height: 750 });
    assert(
      await p.evaluate(
        () => document.documentElement.scrollWidth <= innerWidth,
      ),
    );
    await p.click("#menuToggle");
    await p.waitForSelector("#side");
    assert(await p.getByRole("button", { name: "Toggle theme" }).count());
    assert(await p.locator(".main").evaluate(node => node.inert));
    await p.keyboard.press("Escape");
    assert(!(await p.locator(".main").evaluate(node => node.inert)));
    assert(!(await p.isVisible("#side")));
    requests = [];
    role = "restricted";
    await go("/dashboard");
    assert(
      !requests.includes("/catalog") &&
        !requests.includes("/dashboard/widgets"),
    );
    assert.deepEqual(errors, []);
    console.log("Browser checks passed");
  } finally {
    await browser.close();
  }
})();

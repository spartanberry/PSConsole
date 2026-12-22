(() => {
  const id = (k) => document.getElementById(k),
    body = document.body;
  const key = "psc:" + body.dataset.scope + ":";
  function read(k, defaultValue) {
    try {
      return JSON.parse(localStorage.getItem(key + k)) ?? defaultValue;
    } catch {
      return defaultValue;
    }
  }
  function save(k, v) {
    try {
      localStorage.setItem(key + k, JSON.stringify(v));
    } catch {}
  }
  const design = id("design");
  const root = document.documentElement;
  function theme(mode) {
    root.dataset.theme = mode === "dark" ? "dark" : "light";
    const next = root.dataset.theme === "dark" ? "Light" : "Dark";
    id("themeLbl").textContent = next;
    id("themeBtn").setAttribute("aria-label", "Switch to " + next + " mode");
  }
  const swatches = [...id("swatches").children];
  function setPalette(value) {
    const selected = swatches.find(b => b.dataset.palette === value) || swatches[0];
    root.dataset.palette = selected.dataset.palette;
    for (const button of swatches)
      button.setAttribute("aria-pressed", String(button === selected));
  }
  id("colors").onclick = () => {
    id("palettes").showModal();
    id("swatches").querySelector('[aria-pressed="true"]').focus();
  };
  for (const button of swatches) {
    button.onclick = () => {
      setPalette(button.dataset.palette);
      save("palette:" + design.value, button.dataset.palette);
    };
  }
  function applyDesign() {
    setPalette(read("palette:" + design.value, "default"));
    root.dataset.design = design.value;
    theme(read("theme:" + design.value, "light"));
  }
  design.value = read("design", "classic");
  if (!design.value) design.value = "classic";
  applyDesign();
  design.onchange = () => {
    save("design", design.value);
    applyDesign();
  };
  id("themeBtn").onclick = () => {
    theme(root.dataset.theme === "dark" ? "light" : "dark");
    save("theme:" + design.value, root.dataset.theme);
  };
  function el(tag, text) {
    const e = document.createElement(tag);
    e.textContent = text;
    return e;
  }
  async function request(url, options) {
    const r = await fetch(url, { cache: "no-store", ...options });
    if (r.redirected) throw Error("Session expired. Sign in again.");
    if (!r.ok) throw Error("Request failed (" + r.status + ")");
    return r.json();
  }
  const pages = [...document.querySelectorAll("#side a")];
  const mobile = matchMedia("(max-width:800px)"),
    menu = id("menuToggle");
  const groups = [...id("side").querySelectorAll("details")];
  let rail = read("rail", false);
  function layout() {
    document.querySelector(".layout > .main").inert =
      mobile.matches && body.classList.contains("drawer");
    body.classList.toggle("rail", rail && !mobile.matches);
    menu.setAttribute(
      "aria-expanded",
      mobile.matches ? body.classList.contains("drawer") : !rail,
    );
    for (const group of groups)
      group.open =
        body.classList.contains("rail") ||
        !read(group.firstChild.textContent, false);
  }
  layout();
  groups.forEach(
    (group) =>
      (group.ontoggle = () => {
        if (!body.classList.contains("rail"))
          save(group.firstChild.textContent, !group.open);
      }),
  );
  menu.onclick = () => {
    if (mobile.matches) body.classList.toggle("drawer");
    else save("rail", (rail = !rail));
    layout();
    if (body.classList.contains("drawer")) id("side").querySelector("summary")?.focus();
  };
  function dismiss() {
    body.classList.remove("drawer");
    if (mobile.matches) layout();
  }
  mobile.onchange = () => {
    body.classList.remove("drawer");
    layout();
  };
  document.addEventListener("click", (e) => {
    if (
      body.classList.contains("drawer") &&
      !e.target.closest("#side,#menuToggle")
    )
      dismiss();
  });
  const dialog = id("searchBox"),
    search = dialog.querySelector("input");
  const friendly = (s) =>
    s.Name.replace(/^\d+[-_]/, "")
      .replace(/\.ps1$/i, "")
      .replace(/[-_]/g, " ")
      .replace(/([a-z])([A-Z])/g, "$1 $2");
  const scriptLink = (s) => {
    const a = el("a", friendly(s));
    a.href = "/?open=" + encodeURIComponent(s.Name);
    return a;
  };
  const matches = (s, q) =>
    [friendly(s), s.Name, s.Category, s.Synopsis]
      .join(" ")
      .toLowerCase()
      .includes(q);
  let scripts = [],
    loadStatus = pages.some((a) => a.dataset.key === "run")
      ? "Loading scripts..."
      : "";
  function find() {
    const q = search.value.trim().toLowerCase(),
      list = id("matches");
    list.replaceChildren();
    for (const page of pages.filter((a) =>
      a.textContent.toLowerCase().includes(q),
    )) {
      const a = el("a", page.textContent);
      a.href = page.href;
      list.append(a);
    }
    for (const s of scripts.filter((s) => matches(s, q))) {
      const a = scriptLink(s);
      a.append(" — " + s.Category + " · " + s.Name);
      list.append(a);
    }
    if (loadStatus || !list.childElementCount)
      list.append(el("p", loadStatus || "No matches"));
  }
  id("finder").onclick = () => {
    find();
    if (!dialog.open) dialog.showModal();
    search.select();
  };
  search.oninput = find;
  search.onkeydown = (e) => {
    if (e.key === "Enter") id("matches").querySelector("a")?.click();
  };
  document.addEventListener("keydown", (e) => {
    if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === "k") {
      e.preventDefault();
      id("finder").click();
    }
    if (e.key === "Escape" && body.classList.contains("drawer")) {
      dismiss();
      menu.focus();
    }
  });
  if (id("actions")) {
    const actions = pages.filter(
      (a) => !["dashboard", "config"].includes(a.dataset.key),
    );
    for (const page of actions.slice(0, 6)) {
      const a = page.cloneNode(true);
      a.className = "";
      id("actions").append(a);
    }
    if (!actions.length)
      id("actions").textContent =
        "No tasks enabled. Contact your administrator for access.";
  }
  if (id("widgets"))
    request("/dashboard/widgets")
      .then((j) => (id("widgets").innerHTML = j.html))
      .catch(() => {
        id("widgets").textContent =
          "Account status unavailable. Refresh to retry.";
      });
  if (!loadStatus) return;
  let pins = read("pins", []);
  if (!Array.isArray(pins)) pins = [];
  if (id("upload")) {
    id("upload").onsubmit = async (e) => {
      e.preventDefault();
      if (!confirm("Upload this script to the catalog?")) return;
      const form = e.target;
      try {
        const r = await fetch("/upload", {
          method: "POST",
          body: new FormData(form),
        });
        if (!r.ok) throw Error((await r.text()) || "Upload failed");
        location.assign(r.redirected ? r.url : "/");
      } catch (err) {
        form.querySelector("span").textContent = err.message;
      }
    };
    id("upload").querySelector("button").disabled = false;
  }
  request("/catalog")
    .then((j) => {
      scripts = j.scripts;
      loadStatus = "";
      if (dialog.open) find();
      if (id("available")) {
        id("available").hidden = id("favorites").hidden = false;
        id("available").querySelector("strong").textContent = scripts.length;
        const box = id("favorites").querySelector("div");
        for (const s of scripts.filter((s) => pins.includes(s.Name)))
          box.append(scriptLink(s));
        if (!box.children.length)
          box.textContent = "Pin scripts in the library to see them here.";
      }
      if (id("library")) library();
    })
    .catch((e) => {
      loadStatus = "Library unavailable. " + e.message;
      if (dialog.open) find();
      if (id("total")) id("total").textContent = loadStatus;
      if (id("actions")) id("actions").append(el("span", loadStatus));
    });
  function library() {
    const category = id("category"),
      query = id("query");
    for (const c of new Set(scripts.map((s) => s.Category)))
      category.add(new Option(c, c));
    function draw() {
      const visible = scripts.filter(
        (s) =>
          (!category.value || category.value === s.Category) &&
          matches(s, query.value.trim().toLowerCase()),
      );
      id("total").textContent =
        visible.length + " of " + scripts.length + " scripts";
      id("entries").replaceChildren();
      for (const s of visible) {
        const row = el("div", ""),
          a = scriptLink(s),
          pin = el("button", "");
        row.className = "entry";
        a.append(
          el("small", s.Category + " · " + s.Name),
          el("small", s.Synopsis || ""),
        );
        pin.className = "secondary";
        function label() {
          pin.textContent = pins.includes(s.Name) ? "Unpin" : "Pin";
          pin.setAttribute("aria-label", pin.textContent + " " + friendly(s));
        }
        label();
        pin.onclick = () => {
          pins = pins.includes(s.Name)
            ? pins.filter((n) => n !== s.Name)
            : [...pins, s.Name];
          save("pins", pins);
          label();
        };
        row.append(a, pin);
        id("entries").append(row);
      }
      if (!visible.length) id("entries").textContent = "No matching scripts.";
    }
    query.oninput = category.onchange = draw;
    draw();
    const qs = new URLSearchParams(location.search),
      auto = qs.get("script"),
      name = auto || qs.get("open");
    if (!name) return;
    const s = scripts.find((s) => s.Name === name);
    if (!s) {
      id("total").textContent = "Requested script unavailable.";
      return;
    }
    runner(s, auto && [...qs].length === 1, qs.get("params"));
  }
  function runner(s, auto, params) {
    const panel = id("runner"),
      fields = id("fields"),
      manual = id("manual").querySelector("input");
    id("library").hidden = true;
    panel.hidden = false;
    panel.querySelector("h3").textContent = friendly(s) + " · " + s.Name;
    panel.querySelector("p").textContent = s.Synopsis;
    id("back").onclick = () => location.assign("/");
    const example = s.Example || "";
    const guided = /^\w+=[^;]*(;\w+=[^;]*)*$/.test(example);
    if (guided)
      for (const pair of example.split(";")) {
        const i = pair.indexOf("="),
          label = el("label", pair.slice(0, i)),
          input = el("input", "");
        input.name = label.textContent;
        input.placeholder = pair.slice(i + 1);
        label.append(input);
        fields.append(label);
      }
    id("manual").hidden = !guided;
    manual.checked = !guided || params !== null;
    manual.onchange = () => {
      fields.hidden = manual.checked;
      id("raw").hidden = !manual.checked;
    };
    manual.onchange();
    id("params").placeholder = guided ? example : "Key=Value";
    id("params").value = params || "";
    if (!guided && example)
      panel.querySelector("p").append(el("small", /^\(no parameters\)$/i.test(example)
        ? " No parameters needed."
        : " PowerShell example: " + example + ". Enter parameters here as Key=Value."));
    const run = id("execute"),
      state = id("state");
    function status(kind, text) {
      state.className = "alert " + kind;
      state.textContent = text;
    }
    let generation = 0;
    run.onclick = async () => {
      const data = new FormData();
      data.append("script", s.Name);
      if (manual.checked) {
        for (const pair of id("params").value.split(";").map(part => part.trim()).filter(Boolean)) {
          const i = pair.indexOf("=");
          if (i < 1) {
            status("err", "Use Key=Value for each parameter.");
            return;
          }
          data.append("p_" + pair.slice(0, i).trim(), pair.slice(i + 1).trim());
        }
      } else
        for (const input of fields.querySelectorAll("input"))
          if (input.value.trim())
            data.append("p_" + input.name, input.value.trim());
      const current = ++generation;
      run.disabled = true;
      id("results").hidden = true;
      status("warn", "Running " + s.Name + "...");
      try {
        const j = await request("/run", { method: "POST", body: data });
        const output = j.rows == null ? [] : [].concat(j.rows);
        const rows = output.filter(row => row != null).map(row =>
          typeof row === "object" && !Array.isArray(row) ? row : { Value: row });
        if (!j.ok) status("err", j.error || "Script failed.");
        else
          status(
            "ok",
            rows.length ? "Completed." : "Completed. No rows returned.",
          );
        if (rows.length) results(s, rows, () => current === generation);
      } catch (e) {
        status("err", e.message);
      } finally {
        run.disabled = false;
      }
    };
    // Only built-in Operations reports can run from a link without review.
    const reports = new Set([
      "93-Get-DefenderAlerts.ps1",
      "40-Get-ExpiringCredentials.ps1",
      "81-Get-SdpOpenRequests.ps1",
      "45-Get-XdrAlerts.ps1",
      "30-Get-UnifiDevices.ps1",
      "32-Get-UnifiHealth.ps1",
      "44-Get-UnifiCameras.ps1",
      "61-Get-HyperVClusterNodes.ps1",
      "62-Get-HyperVClusterRoles.ps1",
    ]);
    if (auto && params === null && reports.has(s.Name)) run.click();
  }
  function results(s, rows, isCurrent) {
    const box = id("results"),
      filter = id("filter"),
      density = id("density");
    box.hidden = false;
    filter.value = "";
    id("sent").textContent = "";
    density.value = read("density", "compact");
    density.onchange = () => {
      box.classList.toggle("compact", density.value === "compact");
      save("density", density.value);
    };
    density.onchange();
    const cols = [...new Set(rows.flatMap((r) => Object.keys(r)))];
    const value = (v) =>
      typeof v === "object" && v !== null ? JSON.stringify(v) : String(v ?? "");
    let visible, sort, dir, sending = false;
    const head = el("tr", "");
    box.querySelector("thead").replaceChildren(head);
    for (const c of cols) {
      const th = el("th", ""),
        btn = el("button", c + " ↕");
      btn.onclick = () => {
        dir = sort === c ? -dir : 1;
        sort = c;
        for (const cell of head.children) cell.removeAttribute("aria-sort");
        th.setAttribute("aria-sort", dir === 1 ? "ascending" : "descending");
        draw();
      };
      th.append(btn);
      head.append(th);
    }
    const collator = new Intl.Collator(undefined, { numeric: true });
    function draw() {
      const q = filter.value.toLowerCase();
      visible = rows.filter(
        (r) => !q || cols.some((c) => value(r[c]).toLowerCase().includes(q)),
      );
      if (sort)
        visible.sort(
          (a, b) => dir * (typeof a[sort] === "number" && typeof b[sort] === "number"
            ? a[sort] - b[sort]
            : collator.compare(value(a[sort]), value(b[sort]))),
        );
      id("count").textContent = visible.length + " of " + rows.length + " rows";
      id("csv").disabled = !visible.length;
      id("send").disabled = sending || !visible.length;
      const fragment = document.createDocumentFragment();
      for (const r of visible) {
        const tr = el("tr", "");
        for (const c of cols) tr.append(el("td", value(r[c])));
        fragment.append(tr);
      }
      box.querySelector("tbody").replaceChildren(fragment);
    }
    filter.oninput = draw;
    draw();
    id("csv").onclick = () => {
      const quote = (v) =>
        '"' +
        (/^-\d+(?:\.\d+)?$/.test(value(v)) ? value(v) :
          value(v).replace(/^[=+@\t\r\n-]/, "'$&"))
          .replaceAll('"', '""') +
        '"';
      const lines = [cols, ...visible.map((r) => cols.map((c) => r[c]))].map(
        (row) => row.map(quote).join(","),
      );
      const a = el("a", "");
      a.href = URL.createObjectURL(
        new Blob([lines.join("\r\n")], { type: "text/csv" }),
      );
      a.download = "export.csv";
      a.click();
      setTimeout(() => URL.revokeObjectURL(a.href), 1000);
    };
    id("send").onclick = async () => {
      const to = id("to"),
        sent = id("sent");
      if (!to.value || !to.reportValidity()) {
        sent.textContent = "Enter a valid email address.";
        return;
      }
      if (!confirm("Email " + visible.length + " rows to " + to.value + "?"))
        return;
      const data = new FormData();
      data.append("to", to.value);
      data.append("script", s.Name);
      // The mail renderer takes its headers from the first row.
      const mailRows = visible.map(row => Object.fromEntries(
        cols.map(key => [key, Object.hasOwn(row, key) ? value(row[key]) : ""]),
      ));
      data.append("rows", JSON.stringify(mailRows));
      sending = id("send").disabled = true;
      sent.textContent = "Sending...";
      try {
        const j = await request("/email-results", {
          method: "POST",
          body: data,
        });
        if (isCurrent()) sent.textContent = j.ok ? "Sent." : j.error || "Send failed.";
      } catch (e) {
        if (isCurrent()) sent.textContent = e.message;
      } finally {
        sending = false;
        if (isCurrent()) id("send").disabled = !visible.length;
      }
    };
  }
})();

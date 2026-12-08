"use strict";
var $ = function (id) { return document.getElementById(id); };
var layouts = {}, settings = {};

function say(text, kind) { var s = $("status"); s.textContent = text; s.className = kind || ""; }
function when(iso) { try { return new Date(iso).toLocaleString([], { dateStyle: "short", timeStyle: "short" }); } catch (e) { return ""; } }
function plural(n, w) { return n + " " + w + (n === 1 ? "" : "s"); }

function send(msg) {
  return new Promise(function (resolve) {
    chrome.runtime.sendMessage(msg, function (r) {
      if (chrome.runtime.lastError) resolve({ ok: false, error: chrome.runtime.lastError.message });
      else resolve(r || { ok: false, error: "No answer from the background worker." });
    });
  });
}

function fill(select, names, chosen) {
  select.textContent = "";
  names.forEach(function (n) { var o = document.createElement("option"); o.value = o.textContent = n; select.appendChild(o); });
  if (names.indexOf(chosen) >= 0) select.value = chosen;
}

async function refresh() {
  layouts = await FL.getLayouts();
  settings = await FL.getSettings();
  var names = Object.keys(layouts).sort();

  var list = $("list");
  list.textContent = "";
  names.forEach(function (n) {
    var L = layouts[n];
    var li = document.createElement("li");
    li.title = "Click to select";
    var nm = document.createElement("span"); nm.className = "n"; nm.textContent = n;
    var meta = document.createElement("span"); meta.className = "muted";
    meta.textContent = plural(L.windows.length, "window") + ", " + plural(FL.countTabs(L.windows), "tab");
    var x = document.createElement("button"); x.className = "x"; x.textContent = "×"; x.title = "Delete this layout";
    li.appendChild(nm); li.appendChild(meta); li.appendChild(x);
    li.addEventListener("click", function () { $("name").value = n; say("Saved " + when(L.saved)); });
    x.addEventListener("click", async function (ev) {
      ev.stopPropagation();
      if (!confirm("Delete layout '" + n + "'?")) return;
      await send({ type: "delete", name: n });
      say("Deleted '" + n + "'.", "ok");
      refresh();
    });
    list.appendChild(li);
  });
  $("empty").hidden = names.length > 0;

  var dl = $("names"); dl.textContent = "";
  names.forEach(function (n) { var o = document.createElement("option"); o.value = n; dl.appendChild(o); });
  fill($("startLayout"), names.length ? names : [settings.startLayout], settings.startLayout);

  $("restoreOnStart").checked = settings.restoreOnStart;
  $("autoSave").checked = settings.autoSave;
  $("lazyTabs").checked = settings.lazyTabs;
  $("closeExtra").checked = settings.closeExtra;
  $("startLayout").disabled = !settings.restoreOnStart;
  if (!$("name").value) $("name").value = names.indexOf(settings.startLayout) >= 0 ? settings.startLayout : (names[0] || "default");

  var wins = await FL.snapshot().catch(function () { return []; });
  $("count").textContent = plural(wins.length, "window") + ", " + plural(FL.countTabs(wins), "tab") + " open";
}

function layoutName() {
  var n = $("name").value.trim() || "default";
  if (!FL.validName(n)) { say("Use letters, digits, space, - or _ (up to 40 characters).", "err"); return null; }
  return n;
}

async function run(btn, msg, text) {
  btn.disabled = true;
  say(text);
  var r = await send(msg);
  btn.disabled = false;
  return r;
}

$("save").addEventListener("click", async function () {
  var n = layoutName(); if (!n) return;
  var r = await run($("save"), { type: "save", name: n }, "Saving...");
  if (r.ok) { say("Saved '" + n + "': " + plural(r.result.windows, "window") + ", " + plural(r.result.tabs, "tab") + ".", "ok"); await FL.setSettings({ startLayout: settings.restoreOnStart ? settings.startLayout : n }); refresh(); }
  else say(r.error, "err");
});

$("arrange").addEventListener("click", function () {
  var n = layoutName(); if (!n) return;
  if (!layouts[n]) { say("Save '" + n + "' first, then arrange it.", "err"); return; }
  chrome.tabs.create({ url: chrome.runtime.getURL("editor.html") + "?name=" + encodeURIComponent(n) });
  window.close();
});

$("restore").addEventListener("click", async function () {
  var n = layoutName(); if (!n) return;
  if (!layouts[n]) { say("No saved layout named '" + n + "'.", "err"); return; }
  var r = await run($("restore"), { type: "restore", name: n }, "Restoring...");
  if (r.ok) say("Restored: " + r.result.moved + " moved, " + r.result.opened + " reopened" + (r.result.skipped ? ", " + plural(r.result.skipped, "browser page") + " can't be reopened by extensions" : "") + ".", "ok");
  else say(r.error, "err");
});

["restoreOnStart", "autoSave", "lazyTabs", "closeExtra"].forEach(function (k) {
  $(k).addEventListener("change", async function () {
    var patch = {}; patch[k] = $(k).checked;
    await FL.setSettings(patch);
    $("startLayout").disabled = !$("restoreOnStart").checked;
  });
});
$("startLayout").addEventListener("change", function () { FL.setSettings({ startLayout: $("startLayout").value }); });

$("export").addEventListener("click", async function () {
  var data = JSON.stringify({ app: "FolderLayout", version: 1, layouts: await FL.getLayouts() }, null, 2);
  var a = document.createElement("a");
  a.href = URL.createObjectURL(new Blob([data], { type: "application/json" }));
  a.download = "FolderLayout-browser-layouts.json";
  a.click();
  setTimeout(function () { URL.revokeObjectURL(a.href); }, 5000);
});
$("import").addEventListener("click", function () { $("file").click(); });
$("file").addEventListener("change", async function () {
  var f = $("file").files[0]; if (!f) return;
  try {
    var obj = JSON.parse(await f.text());
    var r = await send({ type: "import", data: obj });
    if (r.ok) say("Imported " + plural(r.result.imported, "layout") + ".", "ok"); else say(r.error, "err");
  } catch (e) { say("That file is not a FolderLayout export.", "err"); }
  $("file").value = "";
  refresh();
});

refresh();

// Support section: copy the Bitcoin address
document.getElementById('copyBtc')?.addEventListener('click', async (e) => {
  const btn = e.currentTarget;
  try { await navigator.clipboard.writeText(document.getElementById('btcAddr').textContent.trim()); btn.textContent = 'Copied'; }
  catch { btn.textContent = 'Select it'; }
  setTimeout(() => { btn.textContent = 'Copy'; }, 1500);
});

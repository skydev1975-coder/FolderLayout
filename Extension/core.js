// FolderLayout (browser) - shared logic. Loaded by the background worker and by the popup.
// Saves every normal browser window (position, size, state, tabs, pinned, active tab, tab groups) and puts
// them back. Everything stays on this computer, in the browser's own extension storage.
"use strict";

var FL = (function () {
  var DEFAULTS = {
    restoreOnStart: false,   // restore the chosen layout when the browser starts
    startLayout: "default",  // which layout "restore at start" uses
    autoSave: false,         // keep the "Auto" layout up to date while you work
    lazyTabs: true,          // reopen background tabs unloaded (saves memory) - they load when you click them
    closeExtra: false        // when restoring, close windows that are not part of the layout
  };
  var NAME_RE = /^[\p{L}\p{N}_\- ]{1,40}$/u;

  function validName(n) { return typeof n === "string" && NAME_RE.test(n); }

  function sleep(ms) { return new Promise(function (r) { setTimeout(r, ms); }); }

  async function getSettings() {
    var d = await chrome.storage.local.get("settings");
    return Object.assign({}, DEFAULTS, d.settings || {});
  }
  async function setSettings(patch) {
    var s = Object.assign(await getSettings(), patch);
    await chrome.storage.local.set({ settings: s });
    return s;
  }
  async function getLayouts() {
    var d = await chrome.storage.local.get("layouts");
    return d.layouts || {};
  }
  async function putLayouts(l) { await chrome.storage.local.set({ layouts: l }); }

  function tabUrl(t) { return t.url || t.pendingUrl || ""; }

  // Pages the browser lets an extension open again
  function openable(u) {
    return /^(https?|ftp|file):/i.test(u) || /^(chrome|edge|about):\/\/newtab\/?$/i.test(u) || u === "about:newtab" || u === "about:blank";
  }
  function isBlank(u) { return !u || /^(chrome|edge|about):(\/\/)?(newtab\/?|blank)$/i.test(u); }

  function normUrl(u) { return String(u || "").replace(/#.*$/, "").replace(/\/$/, ""); }

  async function normalWindows() {
    var wins = await chrome.windows.getAll({ populate: true, windowTypes: ["normal"] });
    return wins.filter(function (w) { return !w.incognito; });
  }

  // ---- save ------------------------------------------------------------------------------
  async function snapshot() {
    var wins = await normalWindows();
    var out = [];
    for (var i = 0; i < wins.length; i++) {
      var w = wins[i];
      var tabs = (w.tabs || []).slice().sort(function (a, b) { return a.index - b.index; });
      var groups = {};
      var list = [];
      for (var j = 0; j < tabs.length; j++) {
        var t = tabs[j];
        var u = tabUrl(t);
        if (!u || /^devtools:/i.test(u)) continue;
        var gid = (typeof t.groupId === "number" && t.groupId >= 0) ? t.groupId : -1;
        if (gid >= 0 && !groups[gid] && chrome.tabGroups) {
          try {
            var g = await chrome.tabGroups.get(gid);
            groups[gid] = { id: gid, title: g.title || "", color: g.color || "grey", collapsed: !!g.collapsed };
          } catch (e) { gid = -1; }
        }
        list.push({ url: u, title: t.title || "", pinned: !!t.pinned, active: !!t.active, group: gid });
      }
      if (!list.length) continue;
      out.push({
        left: w.left, top: w.top, width: w.width, height: w.height,
        state: w.state || "normal", focused: !!w.focused,
        tabs: list, groups: Object.keys(groups).map(function (k) { return groups[k]; })
      });
    }
    return out;
  }

  async function saveLayout(name) {
    if (!validName(name)) throw new Error("Layout names can use letters, digits, space, - and _ (up to 40 characters).");
    var wins = await snapshot();
    if (!wins.length) throw new Error("No browser windows found - nothing saved.");
    var all = await getLayouts();
    all[name] = { saved: new Date().toISOString(), windows: wins };
    await putLayouts(all);
    return { windows: wins.length, tabs: countTabs(wins) };
  }

  function countTabs(wins) { return wins.reduce(function (n, w) { return n + w.tabs.length; }, 0); }

  // ---- restore ---------------------------------------------------------------------------
  function overlap(aUrls, bUrls) {
    var a = {}, b = {}, inter = 0, uni = 0, k;
    aUrls.forEach(function (u) { a[normUrl(u)] = 1; });
    bUrls.forEach(function (u) { b[normUrl(u)] = 1; });
    for (k in a) { uni++; if (b[k]) inter++; }
    return uni ? inter / uni : 0;      // how much of the SAVED window's tabs this open window still has
  }

  async function place(id, sw) {
    if (sw.state === "normal" || !sw.state) {
      await chrome.windows.update(id, { state: "normal", left: sw.left, top: sw.top, width: sw.width, height: sw.height });
    } else {
      await chrome.windows.update(id, { state: sw.state });
    }
  }

  // put the live tabs of an already-open window in the saved order (and pinned state)
  async function applyOrder(winId, sw) {
    var live = (await chrome.tabs.query({ windowId: winId })).sort(function (a, b) { return a.index - b.index; });
    var used = {}, ordered = [];
    sw.tabs.forEach(function (t) {
      for (var i = 0; i < live.length; i++) {
        if (!used[live[i].id] && normUrl(tabUrl(live[i])) === normUrl(t.url)) {
          used[live[i].id] = true; ordered.push({ id: live[i].id, pinned: !!t.pinned }); return;
        }
      }
    });
    live.forEach(function (t) { if (!used[t.id]) ordered.push({ id: t.id, pinned: !!t.pinned }); });
    for (var k = 0; k < ordered.length; k++) {
      try { await chrome.tabs.update(ordered[k].id, { pinned: ordered[k].pinned }); } catch (e) { }
    }
    for (var m = 0; m < ordered.length; m++) {
      try { await chrome.tabs.move(ordered[m].id, { index: m }); } catch (e) { }
    }
  }

  async function openWindow(sw, settings) {
    var kept = sw.tabs.filter(function (t) { return openable(t.url); });
    var skipped = sw.tabs.length - kept.length;
    var opts = { type: "normal", focused: false, left: sw.left, top: sw.top, width: sw.width, height: sw.height };
    if (kept.length) opts.url = kept.map(function (t) { return t.url; });
    var win;
    try {
      win = await chrome.windows.create(opts);
    } catch (e) {
      delete opts.left; delete opts.top; delete opts.width; delete opts.height;
      win = await chrome.windows.create(opts);
    }
    var full = await chrome.windows.get(win.id, { populate: true });
    var tabs = (full.tabs || []).slice().sort(function (a, b) { return a.index - b.index; });

    if (kept.length && tabs.length === kept.length) {
      var activeId = null, byGroup = {};
      for (var i = 0; i < kept.length; i++) {
        var t = kept[i], live = tabs[i];
        if (t.pinned) { try { await chrome.tabs.update(live.id, { pinned: true }); } catch (e) { } }
        if (t.active) activeId = live.id;
        if (t.group >= 0) { (byGroup[t.group] = byGroup[t.group] || []).push(live.id); }
      }
      if (activeId !== null) { try { await chrome.tabs.update(activeId, { active: true }); } catch (e) { } }
      if (chrome.tabGroups && chrome.tabs.group) {
        for (var gid in byGroup) {
          try {
            var newGid = await chrome.tabs.group({ tabIds: byGroup[gid], createProperties: { windowId: win.id } });
            var meta = (sw.groups || []).filter(function (g) { return String(g.id) === gid; })[0];
            if (meta) await chrome.tabGroups.update(newGid, { title: meta.title, color: meta.color, collapsed: meta.collapsed });
          } catch (e) { }
        }
      }
      if (settings.lazyTabs && kept.length > 1) {
        await sleep(700);
        for (var k = 0; k < tabs.length; k++) {
          if (tabs[k].id === activeId) continue;
          try { await chrome.tabs.discard(tabs[k].id); } catch (e) { }
        }
      }
    }
    if (sw.state && sw.state !== "normal") { try { await chrome.windows.update(win.id, { state: sw.state }); } catch (e) { } }
    return { id: win.id, skipped: skipped };
  }

  async function restoreLayout(name, opts) {
    opts = opts || {};
    var all = await getLayouts();
    var L = all[name];
    if (!L) throw new Error("No saved layout named '" + name + "'.");
    var settings = await getSettings();
    var current = await normalWindows();
    var claimed = {};
    var toCreate = [], placed = [];
    var moved = 0, opened = 0, skipped = 0;

    // windows that are already open with (nearly) the same tabs are just moved into place
    L.windows.forEach(function (sw) {
      var best = null, bestScore = 0.59;
      var swUrls = sw.tabs.map(function (t) { return t.url; });
      current.forEach(function (w) {
        if (claimed[w.id]) return;
        var sc = overlap(swUrls, (w.tabs || []).map(tabUrl));
        if (sc > bestScore) { best = w; bestScore = sc; }
      });
      if (best) { claimed[best.id] = true; placed.push({ sw: sw, id: best.id }); } else { toCreate.push(sw); }
    });

    for (var i = 0; i < placed.length; i++) {
      try { await applyOrder(placed[i].id, placed[i].sw); } catch (e) { }
      try { await place(placed[i].id, placed[i].sw); moved++; } catch (e) { }
    }
    for (var j = 0; j < toCreate.length; j++) {
      try {
        var r = await openWindow(toCreate[j], settings);
        placed.push({ sw: toCreate[j], id: r.id });
        skipped += r.skipped;
        opened++;
      } catch (e) { }
    }

    // tidy up: windows that are not part of the layout
    var rest = current.filter(function (w) { return !claimed[w.id]; });
    for (var k = 0; k < rest.length; k++) {
      var w = rest[k];
      var empty = (w.tabs || []).every(function (t) { return isBlank(tabUrl(t)); });
      if (settings.closeExtra || (opts.startup && empty)) {
        try { await chrome.windows.remove(w.id); } catch (e) { }
      }
    }

    var front = placed.filter(function (p) { return p.sw.focused; })[0];
    if (front) { try { await chrome.windows.update(front.id, { focused: true }); } catch (e) { } }
    return { moved: moved, opened: opened, skipped: skipped, total: L.windows.length };
  }

  // used by the arrange page: replace the windows of a saved layout
  async function updateLayout(name, windows) {
    var all = await getLayouts();
    if (!all[name]) throw new Error("No saved layout named '" + name + "'.");
    all[name] = { saved: all[name].saved, edited: new Date().toISOString(), windows: windows };
    await putLayouts(all);
  }

  async function deleteLayout(name) {
    var all = await getLayouts();
    delete all[name];
    await putLayouts(all);
  }

  async function importLayouts(obj) {
    if (!obj || typeof obj !== "object" || !obj.layouts || typeof obj.layouts !== "object") throw new Error("That file is not a FolderLayout export.");
    var all = await getLayouts();
    var n = 0;
    Object.keys(obj.layouts).forEach(function (k) {
      var L = obj.layouts[k];
      if (!validName(k) || !L || !Array.isArray(L.windows)) return;
      var ok = L.windows.every(function (w) { return w && Array.isArray(w.tabs) && w.tabs.every(function (t) { return t && typeof t.url === "string"; }); });
      if (!ok) return;
      all[k] = L; n++;
    });
    await putLayouts(all);
    return n;
  }

  return {
    DEFAULTS: DEFAULTS, validName: validName, sleep: sleep, getSettings: getSettings, setSettings: setSettings,
    getLayouts: getLayouts, saveLayout: saveLayout, restoreLayout: restoreLayout, deleteLayout: deleteLayout,
    importLayouts: importLayouts, updateLayout: updateLayout, snapshot: snapshot, countTabs: countTabs, overlap: overlap, openable: openable
  };
})();

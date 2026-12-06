// FolderLayout (browser) - background worker: runs saves/restores (the popup closes when a window opens),
// auto-save, restore at browser start, toolbar-icon menu and keyboard shortcuts.
"use strict";
if (typeof importScripts === "function") { importScripts("core.js"); }

var AUTO_NAME = "Auto";

function flash(text, color) {
  try {
    chrome.action.setBadgeBackgroundColor({ color: color || "#2d7ff9" });
    chrome.action.setBadgeText({ text: text });
    setTimeout(function () { chrome.action.setBadgeText({ text: "" }); }, 2500);
  } catch (e) { }
}

async function doSave(name) {
  var r = await FL.saveLayout(name);
  flash("OK");
  return r;
}
async function doRestore(name, opts) {
  var r = await FL.restoreLayout(name, opts);
  flash("OK");
  return r;
}
async function currentName() {
  var s = await FL.getSettings();
  return s.startLayout || "default";
}

chrome.runtime.onMessage.addListener(function (msg, sender, sendResponse) {
  var p;
  if (msg.type === "save") p = doSave(msg.name);
  else if (msg.type === "restore") p = doRestore(msg.name, {});
  else if (msg.type === "delete") p = FL.deleteLayout(msg.name).then(function () { return {}; });
  else if (msg.type === "import") p = FL.importLayouts(msg.data).then(function (n) { return { imported: n }; });
  else return false;
  p.then(function (r) { sendResponse({ ok: true, result: r }); },
         function (e) { flash("!", "#d33"); sendResponse({ ok: false, error: String(e && e.message || e) }); });
  return true;       // answer asynchronously
});

// ---- toolbar icon menu + shortcuts ----
function makeMenus() {
  var api = chrome.contextMenus || chrome.menus;
  if (!api) return;
  var ctx = ["action"];
  api.removeAll(function () {
    api.create({ id: "fl-save", title: "Save layout now", contexts: ctx });
    api.create({ id: "fl-restore", title: "Restore layout now", contexts: ctx });
  });
}
chrome.runtime.onInstalled.addListener(makeMenus);
var menuApi = chrome.contextMenus || chrome.menus;
if (menuApi) {
  menuApi.onClicked.addListener(function (info) {
    currentName().then(function (n) {
      if (info.menuItemId === "fl-save") doSave(n).catch(function () { flash("!", "#d33"); });
      if (info.menuItemId === "fl-restore") doRestore(n, {}).catch(function () { flash("!", "#d33"); });
    });
  });
}
chrome.commands.onCommand.addListener(function (cmd) {
  currentName().then(function (n) {
    if (cmd === "save-layout") doSave(n).catch(function () { flash("!", "#d33"); });
    if (cmd === "restore-layout") doRestore(n, {}).catch(function () { flash("!", "#d33"); });
  });
});

// ---- restore when the browser starts ----
chrome.runtime.onStartup.addListener(async function () {
  var s = await FL.getSettings();
  if (!s.restoreOnStart) return;
  await FL.sleep(4000);                       // let the browser finish its own start-up first
  try { await FL.restoreLayout(s.startLayout || "default", { startup: true }); flash("OK"); } catch (e) { }
});

// ---- auto-save (the "Auto" layout), a short while after anything changes ----
async function scheduleAuto() {
  var s = await FL.getSettings();
  if (!s.autoSave) return;
  var a = await chrome.alarms.get("fl-auto");
  if (!a) chrome.alarms.create("fl-auto", { delayInMinutes: 0.5 });
}
chrome.alarms.onAlarm.addListener(async function (a) {
  if (a.name !== "fl-auto") return;
  var s = await FL.getSettings();
  if (!s.autoSave) return;
  try { await FL.saveLayout(AUTO_NAME); } catch (e) { }
});
["onCreated", "onRemoved", "onMoved", "onAttached", "onDetached"].forEach(function (ev) {
  if (chrome.tabs[ev]) chrome.tabs[ev].addListener(scheduleAuto);
});
chrome.tabs.onUpdated.addListener(function (id, info) { if (info.status === "complete" || info.url || "pinned" in info) scheduleAuto(); });
chrome.windows.onRemoved.addListener(scheduleAuto);
chrome.windows.onCreated.addListener(scheduleAuto);
if (chrome.windows.onBoundsChanged) chrome.windows.onBoundsChanged.addListener(scheduleAuto);

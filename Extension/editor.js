"use strict";
var $ = function (id) { return document.getElementById(id); };
var name = new URLSearchParams(location.search).get("name") || "default";
var original = null;      // windows as saved
var wins = null;          // windows being edited
var undoStack = [];
var drag = null;          // { kind: "tab", w, t } | { kind: "win", w }

function clone(o) { return JSON.parse(JSON.stringify(o)); }
function say(text, kind) { var s = $("status"); s.textContent = text; s.className = kind || ""; }
function mode() { return document.querySelector('input[name="mode"]:checked').value; }
function host(u) { try { return new URL(u).hostname.replace(/^www\./, "") || u; } catch (e) { return u; } }

function checkpoint() { undoStack.push(clone(wins)); if (undoStack.length > 100) undoStack.shift(); }
function changed() { return JSON.stringify(wins) !== JSON.stringify(original); }
function updateButtons() {
  $("undo").disabled = undoStack.length === 0;
  $("revert").disabled = !changed();
  $("save").disabled = !changed();
}

// every window needs exactly one active tab, and pinned tabs come first (browsers require that)
function normalize() {
  wins.forEach(function (w) {
    var firstActive = -1;
    w.tabs.forEach(function (t, i) { if (t.active && firstActive < 0) firstActive = i; else t.active = false; });
    if (firstActive < 0 && w.tabs.length) w.tabs[0].active = true;
    var pinned = w.tabs.filter(function (t) { return t.pinned; });
    var rest = w.tabs.filter(function (t) { return !t.pinned; });
    w.tabs = pinned.concat(rest);
  });
  wins = wins.filter(function (w) { return w.tabs.length > 0; });
}

// ---- drag and drop ----
function swapTabs(a, b) {
  var A = wins[a.w].tabs, B = wins[b.w].tabs;
  var ta = A[a.t], tb = B[b.t];
  var ga = ta.group, gb = tb.group;
  A[a.t] = tb; B[b.t] = ta;
  if (a.w !== b.w) { ta.group = -1; tb.group = -1; }      // tab groups belong to one window
}
function moveTab(from, toW, toIndex) {
  var t = wins[from.w].tabs.splice(from.t, 1)[0];
  if (from.w !== toW) t.group = -1;
  if (from.w === toW && from.t < toIndex) toIndex--;
  wins[toW].tabs.splice(toIndex, 0, t);
}
function swapWindows(a, b) {
  var A = wins[a], B = wins[b];
  ["left", "top", "width", "height", "state"].forEach(function (k) { var x = A[k]; A[k] = B[k]; B[k] = x; });
}

function renderMap() {
  var map = $("map");
  map.textContent = "";
  if (!wins.length) return;
  var minX = Infinity, minY = Infinity, maxX = -Infinity, maxY = -Infinity;
  wins.forEach(function (w) {
    var l = w.left || 0, t = w.top || 0;
    minX = Math.min(minX, l); minY = Math.min(minY, t);
    maxX = Math.max(maxX, l + (w.width || 800)); maxY = Math.max(maxY, t + (w.height || 600));
  });
  var W = map.clientWidth, H = map.clientHeight, pad = 8;
  var k = Math.min((W - 2 * pad) / (maxX - minX), (H - 2 * pad) / (maxY - minY));
  wins.forEach(function (w, i) {
    var d = document.createElement("div");
    d.className = "win";
    d.draggable = true;
    d.style.left = (pad + ((w.left || 0) - minX) * k) + "px";
    d.style.top = (pad + ((w.top || 0) - minY) * k) + "px";
    d.style.width = Math.max(40, (w.width || 800) * k) + "px";
    d.style.height = Math.max(30, (w.height || 600) * k) + "px";
    d.innerHTML = "<b>Window " + (i + 1) + "</b><small>" + w.tabs.length + " tab" + (w.tabs.length === 1 ? "" : "s") + (w.state !== "normal" ? " - " + w.state : "") + "</small>";
    d.addEventListener("dragstart", function (e) { drag = { kind: "win", w: i }; e.dataTransfer.effectAllowed = "move"; e.dataTransfer.setData("text/plain", "win"); d.classList.add("dragging"); });
    d.addEventListener("dragend", function () { d.classList.remove("dragging"); drag = null; clearOver(); });
    d.addEventListener("dragover", function (e) { if (drag && drag.kind === "win" && drag.w !== i) { e.preventDefault(); d.classList.add("over"); } });
    d.addEventListener("dragleave", function () { d.classList.remove("over"); });
    d.addEventListener("drop", function (e) {
      e.preventDefault();
      if (drag && drag.kind === "win" && drag.w !== i) { checkpoint(); swapWindows(drag.w, i); render(); say("Swapped the positions of window " + (drag.w + 1) + " and " + (i + 1) + ".", "ok"); }
    });
    map.appendChild(d);
  });
}

function clearOver() { document.querySelectorAll(".over").forEach(function (e) { e.classList.remove("over"); }); }

function renderCols() {
  var cols = $("cols");
  cols.textContent = "";
  wins.forEach(function (w, wi) {
    var col = document.createElement("div");
    col.className = "col";
    var h = document.createElement("h3");
    h.innerHTML = "<b>Window " + (wi + 1) + "</b><span>" + w.width + "×" + w.height + " at " + w.left + "," + w.top + "</span>";
    col.appendChild(h);

    w.tabs.forEach(function (t, ti) {
      var c = document.createElement("div");
      c.className = "tab" + (t.pinned ? " pinned" : "") + (t.active ? " active" : "");
      c.draggable = true;
      var ic = document.createElement("div"); ic.className = "ic"; ic.textContent = (host(t.url)[0] || "?");
      var tt = document.createElement("div"); tt.className = "t";
      var b = document.createElement("b"); b.textContent = t.title || host(t.url);
      var sp = document.createElement("span"); sp.textContent = host(t.url);
      tt.appendChild(b); tt.appendChild(sp);
      var pin = document.createElement("button"); pin.className = "pin"; pin.textContent = "📌"; pin.title = t.pinned ? "Unpin" : "Pin";
      var x = document.createElement("button"); x.className = "x"; x.textContent = "×"; x.title = "Remove this tab from the layout";
      c.appendChild(ic); c.appendChild(tt); c.appendChild(pin); c.appendChild(x);
      pin.addEventListener("click", function () { checkpoint(); t.pinned = !t.pinned; normalize(); render(); });
      x.addEventListener("click", function () { checkpoint(); w.tabs.splice(ti, 1); normalize(); render(); });

      c.addEventListener("dragstart", function (e) { drag = { kind: "tab", w: wi, t: ti }; e.dataTransfer.effectAllowed = "move"; e.dataTransfer.setData("text/plain", "tab"); c.classList.add("dragging"); });
      c.addEventListener("dragend", function () { c.classList.remove("dragging"); drag = null; clearOver(); });
      c.addEventListener("dragover", function (e) { if (drag && drag.kind === "tab" && !(drag.w === wi && drag.t === ti)) { e.preventDefault(); e.stopPropagation(); clearOver(); c.classList.add("over"); } });
      c.addEventListener("dragleave", function () { c.classList.remove("over"); });
      c.addEventListener("drop", function (e) {
        e.preventDefault(); e.stopPropagation();
        if (!drag || drag.kind !== "tab" || (drag.w === wi && drag.t === ti)) return;
        checkpoint();
        if (mode() === "swap") swapTabs(drag, { w: wi, t: ti }); else moveTab(drag, wi, ti);
        normalize(); render();
      });
      col.appendChild(c);
    });
    if (!w.tabs.length) { var em = document.createElement("div"); em.className = "empty"; em.textContent = "Drop tabs here"; col.appendChild(em); }

    // dropping on the empty part of a window moves the tab to its end
    col.addEventListener("dragover", function (e) { if (drag && drag.kind === "tab") { e.preventDefault(); col.classList.add("over"); } });
    col.addEventListener("dragleave", function (e) { if (e.target === col) col.classList.remove("over"); });
    col.addEventListener("drop", function (e) {
      e.preventDefault();
      if (!drag || drag.kind !== "tab") return;
      checkpoint(); moveTab(drag, wi, wins[wi].tabs.length); normalize(); render();
    });
    cols.appendChild(col);
  });
}

function render() { renderMap(); renderCols(); updateButtons(); }

async function persist() {
  normalize();
  await FL.updateLayout(name, wins);
  original = clone(wins);
  undoStack = [];
  render();
}

$("undo").addEventListener("click", function () { if (undoStack.length) { wins = undoStack.pop(); render(); } });
$("revert").addEventListener("click", function () { checkpoint(); wins = clone(original); render(); say("Reverted to the last saved arrangement."); });
$("save").addEventListener("click", async function () {
  try { await persist(); say("Saved. Use Restore (or Save & apply) to put your windows in this arrangement.", "ok"); } catch (e) { say(e.message, "err"); }
});
$("apply").addEventListener("click", async function () {
  try {
    await persist();
    chrome.runtime.sendMessage({ type: "restore", name: name }, function (r) {
      if (!r || !r.ok) say((r && r.error) || "Couldn't apply the layout.", "err");
      else say("Saved and applied: " + r.result.moved + " window(s) moved, " + r.result.opened + " reopened.", "ok");
    });
  } catch (e) { say(e.message, "err"); }
});
window.addEventListener("resize", renderMap);

(async function init() {
  $("lname").textContent = "'" + name + "'";
  var all = await FL.getLayouts();
  if (!all[name]) { say("No saved layout named '" + name + "'.", "err"); return; }
  original = clone(all[name].windows);
  wins = clone(original);
  normalize();
  original = clone(wins);          // normalising on load is not a user change
  render();
})();

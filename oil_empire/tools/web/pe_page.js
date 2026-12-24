/* Added to index.html by tools/build_web.sh: text input and sound on phones. */
(function () {
  /* 1. A real text field.
     The engine draws its fields on a canvas and focuses a hidden element one
     frame after the touch. A phone opens its keyboard only for an element
     that is focused by the touch itself, so nothing appeared. Here a real
     <input> lies exactly over the drawn field: the tap lands on it, and the
     keyboard, the caret, paste and "Done" are the system's own. */
  var el = null, onText = null, onDone = null;
  function make() {
    el = document.createElement("input");
    el.id = "pe-name"; el.type = "text"; el.autocomplete = "off"; el.spellcheck = false;
    el.setAttribute("autocapitalize", "words"); el.setAttribute("autocorrect", "off");
    el.setAttribute("enterkeyhint", "done");
    el.style.cssText = "position:fixed;display:none;z-index:10;box-sizing:border-box;margin:0;border:3px solid #ff9f1c;" +
      "outline:none;background:#fffaf0;color:#1d2b45;font-weight:700;font-family:Nunito,system-ui,sans-serif;touch-action:manipulation;";
    el.addEventListener("input", function () { if (onText) onText(el.value); });
    el.addEventListener("keydown", function (e) { if (e.key === "Enter") { e.preventDefault(); el.blur(); } });
    el.addEventListener("blur", function () { window.scrollTo(0, 0); if (onDone) onDone(el.value); });
    document.body.appendChild(el);
  }
  window.peInput = {
    listen: function (text, done) { onText = text; onDone = done; },
    /* x, y, w, h: parts of the canvas (0..1). */
    place: function (x, y, w, h, max, hint) {
      if (!el) make();
      var r = document.getElementById("canvas").getBoundingClientRect(), s = el.style, px = h * r.height;
      s.left = (r.left + x * r.width) + "px"; s.top = (r.top + y * r.height) + "px";
      s.width = (w * r.width) + "px"; s.height = px + "px"; s.borderRadius = (px * 0.24) + "px";
      s.padding = "0 " + (px * 0.22) + "px";
      s.fontSize = Math.max(16, px * 0.36) + "px"; /* under 16 px iOS zooms the page */
      el.maxLength = max; el.placeholder = hint; el.setAttribute("aria-label", hint);
      if (s.display !== "block") s.display = "block";
    },
    text: function (t) { if (!el) make(); if (el.value !== t) el.value = t; },
    hide: function () { if (el && el.style.display !== "none") { el.blur(); el.style.display = "none"; } },
    focused: function () { return !!el && document.activeElement === el; }
  };

  /* 2. Sound. The engine's audio context is kept, woken inside the touch
     (phones refuse it anywhere else), stopped while the page is hidden, and
     marked as playback so that an iPhone's ring switch does not mute it. */
  var made = [], Real = window.AudioContext || window.webkitAudioContext;
  if (Real) {
    var Kept = function (o) { var c = new Real(o); made.push(c); return c; };
    Kept.prototype = Real.prototype;
    window.AudioContext = Kept;
    if (window.webkitAudioContext) window.webkitAudioContext = Kept;
  }
  function wake() {
    if (document.hidden) return;
    try { if (navigator.audioSession) navigator.audioSession.type = "playback"; } catch (e) {}
    made.forEach(function (c) { if (c.state !== "running" && c.state !== "closed") c.resume().catch(function () {}); });
  }
  ["touchend", "pointerup", "click", "keydown"].forEach(function (n) { window.addEventListener(n, wake, true); });
  document.addEventListener("visibilitychange", function () {
    if (document.hidden) made.forEach(function (c) { if (c.state === "running") c.suspend().catch(function () {}); });
    else wake();
  });
})();

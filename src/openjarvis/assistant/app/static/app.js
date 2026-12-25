"use strict";
// J.A.R.V.I.S. window. All data is inserted with textContent: letters and
// messages are never interpreted as HTML.

const token = (() => {
  const m = location.hash.match(/t=([\w-]+)/);
  if (m) {
    sessionStorage.setItem("jt", m[1]);
    window.history.replaceState(null, "", location.pathname);
  }
  return sessionStorage.getItem("jt") || "";
})();

async function api(path, opts = {}) {
  const res = await fetch(path, {
    ...opts,
    headers: { "X-Jarvis-Token": token, "Content-Type": "application/json", ...(opts.headers || {}) },
  });
  if (!res.ok) {
    let msg = res.statusText;
    try { msg = (await res.json()).detail || msg; } catch (e) { /* not json */ }
    throw new Error(msg);
  }
  return res.json();
}
const post = (path, body) => api(path, { method: "POST", body: JSON.stringify(body || {}) });

function el(tag, cls, text) {
  const node = document.createElement(tag);
  if (cls) node.className = cls;
  if (text !== undefined && text !== null) node.textContent = text;
  return node;
}
const $ = (id) => document.getElementById(id);

function toast(text) {
  const t = $("toast");
  t.textContent = text;
  t.hidden = false;
  clearTimeout(toast._t);
  toast._t = setTimeout(() => (t.hidden = true), 3500);
}

function minutesText(m) {
  m = Math.max(0, Math.round(m || 0));
  const h = Math.floor(m / 60), r = m % 60;
  return h ? `${h} ч ${r} мин` : `${r} мин`;
}

// -- navigation ----------------------------------------------------------------
const loaders = {};
let page = "home";
document.querySelectorAll(".nav > button").forEach((b) =>
  b.addEventListener("click", () => show(b.dataset.page))
);
function show(name) {
  page = name;
  if (name !== "monitor") stopMonitor();
  document.querySelectorAll(".nav > button").forEach((b) => b.classList.toggle("active", b.dataset.page === name));
  document.querySelectorAll(".page").forEach((p) => p.classList.toggle("active", p.id === "page-" + name));
  if (loaders[name]) loaders[name]();
}
document.querySelectorAll("[data-refresh]").forEach((b) =>
  b.addEventListener("click", () => loaders[b.dataset.refresh](true))
);

// -- home: live state ----------------------------------------------------------
const STATUS = {
  idle: ["Ожидаю", "Скажите «Джарвис» или напишите ниже."],
  listening: ["Слушаю", "Говорите, сэр."],
  thinking: ["Думаю", "Секунду…"],
  speaking: ["Говорю", "Скажите «стоп» или нажмите кнопку, чтобы остановить."],
  executing: ["Выполняю", "Многошаговая задача — шаги ниже."],
};

function renderTask(t) {
  const box = $("task");
  box.hidden = !t;
  if (!t) return;
  $("taskTitle").textContent = t.title + (t.done ? " — готово" : "");
  const total = Math.max(1, t.steps.length);
  $("taskBar").style.width = Math.round(100 * (t.done ? total : t.current) / total) + "%";
  const list = $("taskSteps");
  list.replaceChildren();
  t.steps.forEach((step, i) => {
    const cls = i < t.current || t.done ? "done" : i === t.current ? "now" : "";
    list.append(el("li", cls, step));
  });
}
const WHO = { user: "Вы", jarvis: "Джарвис", notice: "Напоминание", system: "" };
let lastId = 0;
let online = false;

function addEntry(e) {
  const box = $("feed");
  const msg = el("div", "msg " + e.who);
  const label = WHO[e.who] ? `${WHO[e.who]} · ${e.at}` : e.at;
  msg.append(el("small", "", label), document.createTextNode(e.text));
  box.append(msg);
  while (box.children.length > 200) box.firstChild.remove();
  box.scrollTop = box.scrollHeight;
}

function renderHealth(items) {
  const box = $("health");
  box.replaceChildren();
  items.forEach((h) => {
    const chip = el("span", "hchip " + (h.ok === true ? "ok" : h.ok === false ? "bad" : "wait"));
    chip.title = h.detail || "";
    chip.append(el("i"), document.createTextNode(h.title));
    box.append(chip);
  });
}

async function poll() {
  try {
    const s = await api("/api/state?after=" + lastId);
    online = true;
    s.log.forEach((e) => { addEntry(e); lastId = Math.max(lastId, e.id); });
    let [title, hint] = STATUS[s.status] || STATUS.idle;
    if (s.status === "idle" && s.listening && s.ears === "command") {
      title = "Слушаю"; hint = "Говорите команду — «Джарвис» повторять не нужно.";
    } else if (s.status === "idle" && s.listening && s.ears === "conversation") {
      title = "Слушаю"; hint = "Можно следующую команду без «Джарвис». «Отбой» — закончить.";
    }
    if (s.mic && s.mic.error) hint = s.mic.error + " Переподключаюсь…";
    renderTask(s.task);
    renderHud(s);
    $("statusText").textContent = title;
    $("statusHint").textContent = s.listening ? hint : "Слушание выключено. Пишите команды ниже.";
    $("micBtn").classList.toggle("on", s.ears !== "wake");
    $("brandStatus").textContent = title.toLowerCase();
    const r = $("reactor");
    r.className = "reactor " + s.status + (s.listening ? "" : " off");
    $("listenToggle").checked = s.listening;
    $("voiceToggle").checked = s.voice;
    const q = s.question;
    $("question").hidden = !q;
    if (q) $("questionText").textContent = q.text;
    if (s.activity) {
      $("tileToday").textContent = minutesText(s.activity.total_minutes);
      $("tileGames").textContent = minutesText(s.activity.game_minutes);
      $("tileNow").textContent = s.activity.away ? "вас нет за ПК" : (s.activity.foreground || "—");
    }
    if (s.next !== undefined) $("tileNext").textContent = s.next || "ничего";
    if (s.health) renderHealth(s.health);
    if (s.counts) {
      $("mailBadge").textContent = s.counts.mail || "";
      $("tgBadge").textContent = s.counts.telegram || "";
    }
  } catch (e) {
    if (online) addEntry({ who: "system", at: "", text: "Нет связи с Jarvis: " + e.message });
    online = false;
    $("brandStatus").textContent = "нет связи";
    renderHud(null);
  }
  setTimeout(poll, document.hidden ? 3000 : 1000);  // light when hidden
}

// -- HUD (stage 10): state strip, microphone wave, clock, live stats ------------
const wave = { levels: new Array(90).fill(0), threshold: 0 };
function renderHud(s) {
  const pill = $("onlinePill");
  pill.textContent = s ? "ONLINE" : "OFFLINE";
  pill.className = "online" + (s ? " on" : "");
  let state = "idle";
  if (s) {
    if (s.status === "idle" && s.outcome) state = s.outcome;
    else if (s.status === "idle" && s.listening && s.ears !== "wake") state = "listening";
    else state = s.status;
  }
  document.querySelectorAll("#states span").forEach((x) =>
    x.classList.toggle("on", !!s && x.dataset.state === state)
  );
  $("reactor").classList.toggle("err", state === "error");
  wave.levels.push(s && s.mic && s.listening ? s.mic.level || 0 : 0);
  wave.levels.shift();
  if (!document.hidden && page === "home") drawWave(state);
}
function drawWave(state) {
  const c = $("wave");
  const g = c.getContext("2d");
  const w = c.width, h = c.height, n = wave.levels.length, bw = w / n;
  g.clearRect(0, 0, w, h);
  const peak = Math.max(1500, ...wave.levels);
  const color = state === "error" ? "#ff5d6c" : state === "listening" ? "#7ee8ff" : "#38d6ff";
  g.fillStyle = color;
  wave.levels.forEach((v, i) => {
    const bar = Math.max(2, (Math.sqrt(v / peak)) * (h - 4));
    g.globalAlpha = 0.25 + 0.75 * (i / n);
    g.fillRect(i * bw + 1, (h - bar) / 2, Math.max(1, bw - 2), bar);
  });
  g.globalAlpha = 1;
}
function tickClock() {
  const d = new Date();
  $("hudClock").textContent = d.toLocaleDateString("ru-RU", { weekday: "short", day: "numeric", month: "long" }) +
    " · " + d.toLocaleTimeString("ru-RU", { hour: "2-digit", minute: "2-digit" });
}
tickClock();
setInterval(tickClock, 15000);

const mb = (b) => (b == null ? "—" : b >= 1e6 ? (b / 1e6).toFixed(1) + " МБ/с" : Math.round(b / 1e3) + " КБ/с");
async function homeStats() {
  if (page !== "home" || document.hidden) return;
  try {
    const m = await api("/api/monitor");
    $("hCpu").textContent = Math.round(m.cpu) + "%";
    $("hRam").textContent = Math.round(m.ram_percent) + "%";
    const g = m.gpus && m.gpus[0];
    $("hGpu").textContent = g ? `${g.load ?? "—"}% · ${g.temp ?? "—"}°` : "нет данных";
    $("hNet").textContent = m.rates && m.rates.net_down != null ? "↓ " + mb(m.rates.net_down) : "—";
  } catch (e) { /* the state line shows the connection problem */ }
}
homeStats();
setInterval(homeStats, 15000);

$("sayForm").addEventListener("submit", async (ev) => {
  ev.preventDefault();
  const input = $("sayInput");
  const text = input.value.trim();
  if (!text) return;
  input.value = "";
  try { await post("/api/say", { text }); } catch (e) { toast(e.message); }
});
$("micBtn").addEventListener("click", () => post("/api/listen").catch((e) => toast(e.message)));
$("stopBtn").addEventListener("click", () => post("/api/stop").catch((e) => toast(e.message)));
document.querySelectorAll("[data-answer]").forEach((b) =>
  b.addEventListener("click", () => post("/api/answer", { text: b.dataset.answer }))
);
$("listenToggle").addEventListener("change", (e) => post("/api/toggle", { listening: e.target.checked }));
$("voiceToggle").addEventListener("change", (e) => post("/api/toggle", { voice: e.target.checked }));
document.addEventListener("keydown", (e) => {
  if (e.key === "Escape") post("/api/stop");
});

// -- agenda ------------------------------------------------------------------------
const KINDS = { reminder: "Напоминания", event: "События", task: "Задачи", birthday: "Дни рождения" };
const REPEAT = { daily: "каждый день", weekly: "каждую неделю", monthly: "каждый месяц", yearly: "каждый год" };

function itemRow(item) {
  const row = el("div", "row" + (item.overdue ? " overdue" : ""));
  row.append(el("span", "when", item.due_text || "без даты"));
  const what = el("span", "what", item.title);
  const extra = [item.details, REPEAT[item.recurrence]].filter(Boolean).join(" · ");
  if (extra) what.append(el("small", "", extra));
  row.append(what);
  const acts = el("span", "acts");
  if (item.kind === "task" || item.kind === "reminder") {
    const done = el("button", "", "✓");
    done.title = "Готово";
    done.onclick = async () => { await post(`/api/items/${item.id}/done`); loaders.agenda(); };
    acts.append(done);
  }
  const del = el("button", "", "✕");
  del.title = "Удалить";
  del.onclick = async () => {
    if (!confirm(`Удалить «${item.title}»?`)) return;
    await api(`/api/items/${item.id}`, { method: "DELETE" });
    loaders.agenda();
  };
  acts.append(del);
  row.append(acts);
  return row;
}

loaders.agenda = async () => {
  const box = $("agendaCols");
  try {
    const data = await api("/api/agenda");
    box.replaceChildren();
    const cal = el("div", "card");
    cal.append(el("h4", "", "Google Календарь · 7 дней"));
    if (!data.calendar.length) cal.append(el("div", "empty", "Событий нет"));
    data.calendar.forEach((ev) => {
      const row = el("div", "row");
      row.append(el("span", "when", ev.due_text));
      const what = el("span", "what", ev.title);
      if (ev.location) what.append(el("small", "", ev.location));
      row.append(what);
      cal.append(row);
    });
    Object.entries(KINDS).forEach(([kind, title]) => {
      const card = el("div", "card");
      card.append(el("h4", "", title));
      const items = data.groups[kind] || [];
      if (!items.length) card.append(el("div", "empty", "Пусто"));
      items.forEach((it) => card.append(itemRow(it)));
      box.append(card);
    });
    box.append(cal);
  } catch (e) {
    box.replaceChildren(el("p", "err", "Не удалось загрузить: " + e.message));
  }
};

// -- mail and Telegram -----------------------------------------------------------
loaders.mail = async () => {
  const box = $("mailList");
  box.replaceChildren(el("div", "empty", "Загружаю…"));
  try {
    const data = await api("/api/mail");
    box.replaceChildren();
    if (!data.connected) {
      box.append(el("p", "empty", "Gmail не подключён. Подключение: uv run jarvis assistant mail connect"));
      return;
    }
    if (data.error) box.append(el("p", "err", data.error));
    if (!data.letters.length && !data.error) box.append(el("p", "empty", "Новых писем нет."));
    data.letters.forEach((m) => {
      const row = el("div", "row");
      row.append(el("span", "n", m.n));
      const what = el("span", "what", `${m.sender}: ${m.subject || "(без темы)"}`);
      what.append(el("small", "", m.snippet));
      row.append(what, el("span", "when", m.date));
      const acts = el("span", "acts");
      const brief = el("button", "", "Кратко");
      brief.onclick = () => { post("/api/say", { text: `кратко письмо ${m.n}` }); show("home"); };
      acts.append(brief);
      row.append(acts);
      box.append(row);
    });
  } catch (e) {
    box.replaceChildren(el("p", "err", "Не удалось загрузить: " + e.message));
  }
};

loaders.telegram = async () => {
  const box = $("tgList");
  box.replaceChildren(el("div", "empty", "Загружаю…"));
  try {
    const data = await api("/api/telegram");
    box.replaceChildren();
    if (!data.connected) {
      box.append(el("p", "empty", "Telegram не подключён. Подключение: uv run jarvis assistant telegram connect"));
      return;
    }
    if (data.error) box.append(el("p", "err", data.error));
    if (!data.chats.length && !data.error) box.append(el("p", "empty", "Новых сообщений нет."));
    data.chats.forEach((c) => {
      const row = el("div", "row");
      row.append(el("span", "n", c.unread));
      const what = el("span", "what", c.title + (c.group ? " (группа)" : ""));
      what.append(el("small", "", c.last));
      row.append(what);
      const acts = el("span", "acts");
      const read = el("button", "", "Пересказать");
      read.onclick = () => { post("/api/say", { text: `кратко что пишет ${c.title}` }); show("home"); };
      acts.append(read);
      row.append(acts);
      box.append(row);
    });
  } catch (e) {
    box.replaceChildren(el("p", "err", "Не удалось загрузить: " + e.message));
  }
};

// -- music -------------------------------------------------------------------------
function formValues(form) {
  return Object.fromEntries(new FormData(form).entries());
}
async function musicAction(path, body, method = "POST") {
  try {
    const res = await api(path, { method, body: body ? JSON.stringify(body) : undefined });
    if (res.message) toast(res.message);
  } catch (e) { toast(e.message); }
  loaders.music();
}
let volumeBusy = false;

loaders.music = async () => {
  let data;
  try { data = await api("/api/music"); } catch (e) { toast(e.message); return; }
  const now = data.now;
  $("npTitle").textContent = now && now.title ? [now.artist, now.title].filter(Boolean).join(" — ") : "Ничего не играет";
  $("npLabel").textContent = now ? (now.status === "playing" ? "Сейчас играет" : "На паузе") : "Сейчас";
  $("npPlaylist").textContent = data.player
    ? `Плейлист «${data.player.name}»: ${data.player.index} из ${data.player.total}` : "";
  if (!volumeBusy && data.volume !== null && data.volume !== undefined) {
    $("volume").value = data.volume;
    $("volumeText").textContent = data.volume + "%";
  }

  // Rebuild the lists only when they changed: an add field being typed in
  // must not be wiped by the 4-second refresh.
  const signature = JSON.stringify([data.playlists, data.favorites]);
  if (signature === loaders.music.last) return;
  loaders.music.last = signature;
  const box = $("playlists");
  box.replaceChildren();
  if (!data.playlists.length) box.append(el("p", "empty", "Плейлистов пока нет."));
  data.playlists.forEach((pl) => {
    const card = el("div", "card pl");
    const head = el("div", "pl-head");
    head.append(el("h4", "", pl.title));
    const play = el("button", "", "▶ Играть");
    play.onclick = () => musicAction("/api/music/play", { name: pl.title });
    const mix = el("button", "", "🔀");
    mix.title = "Вперемешку";
    mix.onclick = () => musicAction("/api/music/play", { name: pl.title, shuffle: true });
    const addNow = el("button", "ghost", "+ эта песня");
    addNow.title = "Добавить то, что играет сейчас";
    addNow.onclick = () => musicAction("/api/music/add", { name: pl.title, current: true });
    const del = el("button", "ghost", "✕");
    del.title = "Удалить плейлист";
    del.onclick = () => {
      if (confirm(`Удалить плейлист «${pl.title}» (${pl.tracks.length} песен)?`)) musicAction(`/api/music/playlists/${pl.id}`, null, "DELETE");
    };
    head.append(play, mix, addNow, del);
    card.append(head);
    if (pl.url) card.append(el("div", "dim", "Ссылка: " + pl.url));
    pl.tracks.forEach((t) => {
      const row = el("div", "row");
      row.append(el("span", "n", t.n), el("span", "what", [t.artists, t.title].filter(Boolean).join(" — ")));
      const acts = el("span", "acts");
      const rm = el("button", "", "✕");
      rm.title = "Убрать из плейлиста";
      rm.onclick = () => musicAction(`/api/music/tracks/${t.id}`, null, "DELETE");
      acts.append(rm);
      row.append(acts);
      card.append(row);
    });
    const add = el("form", "inline");
    const input = el("input");
    input.placeholder = "Добавить песню или артиста…";
    input.maxLength = 200;
    add.append(input, el("button", "", "Добавить"));
    add.onsubmit = (ev) => {
      ev.preventDefault();
      if (input.value.trim()) musicAction("/api/music/add", { name: pl.title, query: input.value.trim() });
    };
    card.append(add);
    box.append(card);
  });

  const fav = $("favorites");
  fav.replaceChildren();
  if (!data.favorites.length) fav.append(el("span", "empty", "Пока никого."));
  data.favorites.forEach((a) => {
    const chip = el("span", "chip", a);
    const x = el("button", "", "✕");
    x.onclick = () => musicAction("/api/music/favorites/remove", { artist: a });
    chip.append(x);
    fav.append(chip);
  });
};

document.querySelectorAll("[data-ctl]").forEach((b) =>
  b.addEventListener("click", () => musicAction("/api/music/control", { command: b.dataset.ctl }))
);
$("volume").addEventListener("input", (e) => { volumeBusy = true; $("volumeText").textContent = e.target.value + "%"; });
$("volume").addEventListener("change", async (e) => {
  await musicAction("/api/music/volume", { percent: Number(e.target.value) });
  volumeBusy = false;
});
$("newPlaylist").addEventListener("submit", (ev) => {
  ev.preventDefault();
  const { name } = formValues(ev.target);
  if (name.trim()) musicAction("/api/music/create", { name: name.trim() });
  ev.target.reset();
});
$("newFavorite").addEventListener("submit", (ev) => {
  ev.preventDefault();
  const { artist } = formValues(ev.target);
  if (artist.trim()) musicAction("/api/music/favorites", { artist: artist.trim() });
  ev.target.reset();
});
$("linkForm").addEventListener("submit", (ev) => {
  ev.preventDefault();
  const { name, url } = formValues(ev.target);
  if (name.trim() && url.trim()) musicAction("/api/music/link", { name: name.trim(), url: url.trim() });
  ev.target.reset();
});

// -- activity ----------------------------------------------------------------------
function bar(label, minutes, max, kind) {
  const row = el("div", "bar");
  const track = el("div", "track");
  const fill = el("div", "fill " + (kind || ""));
  fill.style.width = Math.max(2, Math.round((100 * minutes) / Math.max(max, 1))) + "%";
  track.append(fill);
  row.append(el("span", "", label), track, el("span", "", minutesText(minutes)));
  return row;
}

loaders.activity = async () => {
  try {
    const data = await api("/api/activity");
    if (!data.available) {
      $("actTiles").replaceChildren(el("p", "empty", "Монитор активности выключен."));
      return;
    }
    const t = data.today;
    const tiles = [
      ["За компьютером сегодня", minutesText(t.total_minutes)],
      ["В играх", minutesText(t.game_minutes)],
      ["Видео", minutesText(t.video_minutes)],
      ["Компьютер включён", minutesText(t.uptime_minutes)],
      ["Без действий", t.away ? "вас нет" : `${t.idle_seconds} с`],
    ];
    Object.values(t.sessions || {}).forEach((s) =>
      tiles.push([s.app === "video" ? "Видео сейчас" : "Игра сейчас", `${s.app === "video" ? "" : s.app + " · "}${minutesText(s.minutes)}`])
    );
    $("actTiles").replaceChildren(...tiles.map(([k, v]) => {
      const tile = el("div", "tile");
      tile.append(el("small", "", k), el("b", "", v));
      return tile;
    }));
    const max = Math.max(1, ...t.apps.map((a) => a.minutes));
    $("actApps").replaceChildren(...(t.apps.length ? t.apps.map((a) => bar(a.app, a.minutes, max, a.kind)) : [el("div", "empty", "Пока ничего")]));
    const wmax = Math.max(1, ...data.week.map((d) => d.total_minutes));
    $("actWeek").replaceChildren(...data.week.map((d) => bar(d.day.split("-").reverse().slice(0, 2).join("."), d.total_minutes, wmax)));
  } catch (e) {
    $("actTiles").replaceChildren(el("p", "err", "Не удалось загрузить: " + e.message));
  }
};

// -- log -----------------------------------------------------------------------------
const DECISION = { allowed: "разрешено", confirmed: "подтверждено", granted: "всегда", denied: "отказ", blocked: "запрещено" };
loaders.log = async () => {
  try {
    const data = await api("/api/log?limit=150");
    $("logRows").replaceChildren(...data.actions.map((a) => {
      const tr = el("tr");
      const when = new Date(a.ts).toLocaleString("ru-RU", { day: "2-digit", month: "2-digit", hour: "2-digit", minute: "2-digit" });
      const params = (() => { try { return Object.values(JSON.parse(a.params || "{}")).join(", "); } catch (e) { return ""; } })();
      tr.append(el("td", "", when), el("td", "", a.action), el("td", "", a.utterance || params),
        el("td", "", DECISION[a.decision] || a.decision), el("td", a.success ? "ok" : "no", a.success ? "✓" : "✕"));
      return tr;
    }));
  } catch (e) {
    $("logRows").replaceChildren(el("tr", "err", "Не удалось загрузить: " + e.message));
  }
};

// -- settings ------------------------------------------------------------------------
const LABELS = {
  "reminders.enabled": "Напоминать о перерывах",
  "reminders.game_minutes": "Перерыв после игры, минут",
  "reminders.video_minutes": "Перерыв после видео, минут",
  "reminders.repeat_minutes": "Повторять напоминание через, минут",
  "reminders.break_minutes": "Перерыв считается от, минут",
  "speech.max_spoken_sentences": "Сколько предложений говорить вслух (0 — всё)",
  "speech.barge_in": "Останавливаться на «стоп» голосом",
  "speech.wake_command_seconds": "После «Джарвис» ждать команду, секунд",
  "speech.conversation_seconds": "Слушать без «Джарвис» после ответа, секунд (0 — нет)",
  "speech.mic_sensitivity": "Чувствительность микрофона (1 — только громко, 10 — тихую речь)",
  "assistant.mail_notify": "Говорить о новых письмах",
  "assistant.telegram_notify": "Говорить о новых сообщениях Telegram",
  "assistant.telegram_include_bots": "Показывать сообщения ботов",
  "assistant.comms_check_minutes": "Проверять почту и Telegram каждые, минут",
  "assistant.close_to_tray": "Крестик сворачивает Jarvis в трей (фоновый режим)",
};
LABELS["assistant.system_alerts"] = "Предупреждать о перегреве, памяти, батарее и диске";
LABELS["speech.noise_suppression"] = "Подавлять шум вентилятора и гул, не слушать фразы без речи";
LABELS["speech.english_commands"] = "Понимать команды на английском (Jarvis, open Discord)";
LABELS["speech.voice_speed"] = "Скорость речи (0.5 — медленно, 2 — быстро)";
const FORMS = {
  settingsForm: ["reminders.enabled", "reminders.game_minutes", "reminders.video_minutes",
    "reminders.repeat_minutes", "reminders.break_minutes", "assistant.close_to_tray",
    "assistant.telegram_include_bots"],
  voiceForm: ["speech.mic_sensitivity", "speech.wake_command_seconds", "speech.conversation_seconds",
    "speech.barge_in", "speech.noise_suppression", "speech.english_commands"],
  speechForm: ["speech.voice_speed", "speech.max_spoken_sentences"],
  autoForm: ["assistant.system_alerts", "assistant.mail_notify", "assistant.telegram_notify",
    "assistant.comms_check_minutes"],
};
let settingsCache = null;
async function renderForm(id) {
  const form = $(id);
  try {
    settingsCache = await api("/api/settings");
  } catch (e) {
    form.replaceChildren(el("p", "err", "Не удалось загрузить: " + e.message));
    return;
  }
  form.replaceChildren();
  FORMS[id].forEach((key) => {
    const value = settingsCache.values[key];
    form.append(el("label", "", LABELS[key] || key));
    const input = el("input");
    input.name = key;
    if (typeof value === "boolean") { input.type = "checkbox"; input.checked = value; }
    else {
      input.type = "number"; input.value = value ?? "";
      if (key === "speech.voice_speed") { input.step = "0.05"; input.min = "0.5"; input.max = "2"; }
    }
    form.append(input);
  });
  const save = el("button", "save", "Сохранить");
  save.type = "submit";
  form.append(save);
}
Object.keys(FORMS).forEach((id) => $(id).addEventListener("submit", async (ev) => {
  ev.preventDefault();
  const body = {};
  ev.target.querySelectorAll("input").forEach((i) => {
    body[i.name] = i.type === "checkbox" ? i.checked : Number(i.value);
  });
  try { await post("/api/settings", body); toast("Сохранено"); } catch (e) { toast(e.message); }
}));
async function loadAutostart() {
  try {
    const a = await api("/api/autostart");
    document.querySelectorAll(".autostartBox").forEach((b) => { b.checked = a.enabled; b.disabled = !a.available; });
  } catch (e) { /* not on Windows */ }
}
document.querySelectorAll(".autostartBox").forEach((box) => box.addEventListener("change", async (e) => {
  try {
    const r = await post("/api/autostart", { enabled: e.target.checked });
    document.querySelectorAll(".autostartBox").forEach((b) => (b.checked = r.enabled));
    toast(r.enabled ? "Автозапуск включён" : "Автозапуск выключен");
  } catch (err) { toast(err.message); }
}));
loaders.settings = async () => { await renderForm("settingsForm"); loadAutostart(); };
loaders.voice = async () => {
  await renderForm("voiceForm");
  await renderForm("speechForm");
  const info = $("voiceInfo");
  info.replaceChildren();
  try {
    const ai = await api("/api/ai");
    kv(info, "Синтез речи", ai.tts === "fish_audio" ? "Fish Audio (облако)" : ai.tts || "—");
    kv(info, "Распознавание", "Whisper " + (ai.stt_model || "") + " (на этом ПК)");
    kv(info, "Язык", ai.language || "—");
    kv(info, "Остановить речь", settingsCache?.locked?.["speech.stop_hotkey"] || "ctrl+alt+s");
  } catch (e) { /* the forms above still work */ }
};
const ST_MARK = { ok: "✓", fail: "!", manual: "…", skip: "–" };
const ST_CLASS = { ok: "ok", fail: "warn", manual: "info", skip: "info" };
async function showSelftest() {
  let st;
  try { st = await api("/api/selftest"); } catch (e) { return; }
  const list = $("selftestList");
  $("selftestBtn").disabled = st.running;
  if (st.running) {
    $("selftestSummary").textContent = `Идёт проверка… шаг ${st.step || 1} из 17`;
    setTimeout(showSelftest, 1500);
  } else if (st.summary) {
    $("selftestSummary").textContent = `${st.summary} ${st.finished ? "(" + st.finished + ")" : ""}`;
  }
  if (!st.checks) return;
  list.replaceChildren();
  st.checks.forEach((c) => {
    const row = el("div", "check " + (ST_CLASS[c.status] || "info"));
    row.append(el("span", "mark", ST_MARK[c.status] || "·"), el("b", "", `${c.num}. ${c.title}`));
    if (c.detail) row.append(el("span", "detail", c.detail));
    list.append(row);
  });
}
$("selftestBtn").addEventListener("click", async () => {
  try {
    await post("/api/selftest", { live: $("selftestLive").checked });
    showSelftest();
  } catch (e) { toast(e.message); }
});
loaders.security = async () => {
  showSelftest();
  loadSecurity();
  try {
    const data = settingsCache || (await api("/api/settings"));
    $("lockedSettings").replaceChildren(
      el("p", "", `Отправка писем без черновика: ${data.locked["assistant.mail_allow_send"] ? "включена" : "выключена"}. ` +
        `Отправка в Telegram: ${data.locked["assistant.telegram_allow_send"] ? "включена" : "выключена"}.`),
      el("p", "", "Эти разрешения нельзя менять из окна, только вручную командой jarvis config set — чтобы ни сайт, ни ошибка модели не могли их включить.")
    );
  } catch (e) { /* checks above still show */ }
};
function kv(box, key, value) {
  const row = el("div", "kvrow");
  row.append(el("span", "", key), el("b", "", value));
  box.append(row);
}

// -- applications ------------------------------------------------------------------
const SOURCES = { start: "Пуск", steam: "Steam", epic: "Epic" };
let appsTimer = 0;
loaders.apps = async () => {
  let data;
  try {
    data = await api(`/api/apps?q=${encodeURIComponent($("appsSearch").value)}&kind=${$("appsKind").value}`);
  } catch (e) { $("appsList").replaceChildren(el("p", "err", e.message)); return; }
  $("appsTotal").textContent = `всего ${data.total}`;
  const list = $("appsList");
  list.replaceChildren();
  if (data.hint) list.append(el("p", "hint", data.hint));
  if (!data.apps.length) list.append(el("p", "empty", "Ничего не нашёл. Попробуйте другое слово или обновите список."));
  data.apps.forEach((a) => {
    const row = el("div", "row");
    const what = el("span", "what", a.name);
    what.append(el("small", "", ` ${a.kind === "game" ? "игра" : "программа"} · ${SOURCES[a.source] || a.source}`));
    if (a.path) what.title = a.path;
    const acts = el("span", "acts");
    const btn = el("button", "", "Открыть");
    btn.onclick = () => post("/api/apps/open", { name: a.name }).then(() => toast("Открываю " + a.name)).catch((e) => toast(e.message));
    acts.append(btn);
    row.append(what, acts);
    list.append(row);
  });
  const aliases = $("aliasList");
  aliases.replaceChildren();
  const entries = Object.entries(data.aliases);
  if (!entries.length) aliases.append(el("p", "empty", "Пока нет."));
  entries.forEach(([alias, name]) => {
    const row = el("div", "row");
    row.append(el("span", "what", `«${alias}» → ${name}`));
    const btn = el("button", "ghost", "✕");
    btn.onclick = async () => { await api("/api/apps/alias/" + encodeURIComponent(alias), { method: "DELETE" }); loaders.apps(); };
    const acts = el("span", "acts"); acts.append(btn); row.append(acts);
    aliases.append(row);
  });
};
$("appsSearch").addEventListener("input", () => { clearTimeout(appsTimer); appsTimer = setTimeout(loaders.apps, 250); });
$("appsKind").addEventListener("change", () => loaders.apps());
$("appsRefresh").addEventListener("click", async () => {
  try { await post("/api/apps/refresh"); toast("Обновляю список программ — это до минуты."); } catch (e) { toast(e.message); }
  setTimeout(loaders.apps, 30000);
});
$("aliasForm").addEventListener("submit", async (ev) => {
  ev.preventDefault();
  const f = ev.target;
  try {
    const r = await post("/api/apps/alias", { alias: f.alias.value, name: f.name.value });
    toast(`Запомнил: «${f.alias.value}» — это ${r.app}`);
    f.reset(); loaders.apps();
  } catch (e) { toast(e.message); }
});

// -- memory ------------------------------------------------------------------------
const KINDS_RU = { reminder: "напоминаний", task: "задач", event: "событий", birthday: "дней рождения", note: "заметок" };
loaders.memory = async () => {
  let data;
  try { data = await api("/api/memory"); } catch (e) { $("memNotes").replaceChildren(el("p", "err", e.message)); return; }
  $("memCounts").textContent = Object.entries(data.counts).map(([k, n]) => `${n} ${KINDS_RU[k]}`).join(" · ");
  const notes = $("memNotes");
  notes.replaceChildren();
  if (!data.notes.length) notes.append(el("p", "empty", "Заметок нет. Скажите «запиши заметку …» или добавьте ниже."));
  data.notes.forEach((n) => {
    const row = el("div", "row");
    row.append(el("span", "what", n.title));
    const acts = el("span", "acts");
    const del = el("button", "ghost", "✕");
    del.onclick = async () => {
      if (!confirm("Удалить заметку «" + n.title + "»?")) return;
      await api("/api/items/" + n.id, { method: "DELETE" }); loaders.memory();
    };
    acts.append(del); row.append(acts); notes.append(row);
  });
  const prefs = $("memPrefs");
  prefs.replaceChildren();
  const entries = Object.entries(data.prefs);
  if (!entries.length) prefs.append(el("p", "empty", "Пока ничего."));
  entries.forEach(([k, v]) => {
    const row = el("div", "row");
    row.append(el("span", "what", `${k}: ${v}`));
    const del = el("button", "ghost", "✕");
    del.onclick = async () => {
      if (!confirm("Забыть «" + k + "»?")) return;
      await api("/api/memory/prefs/" + encodeURIComponent(k), { method: "DELETE" }); loaders.memory();
    };
    const acts = el("span", "acts"); acts.append(del); row.append(acts); prefs.append(row);
  });
};
$("noteForm").addEventListener("submit", async (ev) => {
  ev.preventDefault();
  try { await post("/api/memory/note", { text: ev.target.text.value }); ev.target.reset(); loaders.memory(); } catch (e) { toast(e.message); }
});

// -- automation --------------------------------------------------------------------
const REPEAT_RU = { daily: "каждый день", weekly: "каждую неделю", monthly: "каждый месяц", yearly: "каждый год" };
loaders.automation = async () => {
  await renderForm("autoForm");
  loadAutostart();
  const box = $("autoRepeating");
  box.replaceChildren();
  let data;
  try { data = await api("/api/automation"); } catch (e) { box.append(el("p", "err", e.message)); return; }
  if (!data.repeating.length) box.append(el("p", "empty", "Повторяющихся нет."));
  data.repeating.forEach((i) => {
    const row = el("div", "row");
    const what = el("span", "what", i.title);
    what.append(el("small", "", ` ${REPEAT_RU[i.recurrence] || i.recurrence}${i.due_text ? " · следующее " + i.due_text : ""}`));
    row.append(what);
    box.append(row);
  });
  box.append(el("p", "hint", `Дней рождения в памяти: ${data.birthdays} — о них Jarvis напоминает каждый год сам.`));
};

// -- AI ----------------------------------------------------------------------------
const gb = (b) => (b ? (b / 1e9).toFixed(1) + " ГБ" : "");
loaders.ai = async () => {
  const info = $("aiInfo"), costs = $("aiCosts"), sel = $("aiModel");
  info.replaceChildren(); costs.replaceChildren(); sel.replaceChildren();
  let ai;
  try { ai = await api("/api/ai"); } catch (e) { info.append(el("p", "err", e.message)); return; }
  kv(info, "Сейчас", ai.model || "не выбрана");
  kv(info, "Ollama", ai.ollama ? "работает" : "не отвечает");
  const loaded = ai.models.find((m) => m.loaded);
  kv(info, "В видеопамяти", loaded ? loaded.name : "нет (загрузится при первом вопросе)");
  kv(info, "Понимание своих слов", ai.interpreter ? "включено" : "выключено");
  ai.models.forEach((m) => {
    const o = el("option", "", `${m.name} ${m.params ? "· " + m.params : ""} ${gb(m.size)}`);
    o.value = m.name; o.selected = m.name === ai.model; sel.append(o);
  });
  $("aiModelHint").textContent = ai.models.length
    ? "Модели скачиваются командой ollama pull. Большая модель умнее, но медленнее и занимает видеопамять."
    : "Ollama не вернула список моделей.";
  kv(costs, "Мозг (Ollama, " + (ai.model || "—") + ")", "бесплатно, на этом ПК");
  kv(costs, "Распознавание речи (Whisper)", "бесплатно, на этом ПК");
  kv(costs, "Голос (" + (ai.tts === "fish_audio" ? "Fish Audio" : ai.tts || "—") + ")",
    ai.tts === "fish_audio" ? "платно: по объёму озвученного текста, тариф и остаток — в личном кабинете fish.audio" : "—");
  kv(costs, "Gmail, Google Календарь, Telegram", "бесплатно (ваши аккаунты)");
  kv(costs, "Поиск и новости в интернете", "бесплатно, без ключей");
  kv(costs, "Проверка скорости (Cloudflare)", "бесплатно, ~25 МБ трафика за проверку");
};
async function checkUpdates() {
  const info = $("updInfo"), msg = $("updMsg"), btn = $("updApply");
  info.replaceChildren(); btn.hidden = true; msg.textContent = "Проверяю…";
  let u;
  try { u = await api("/api/update"); } catch (e) { msg.textContent = e.message; return; }
  const cur = u.current || {};
  kv(info, "Установлено", cur.kind === "installed" ? "установщиком" : cur.kind === "git" ? "копия для разработки (git)" : "вручную");
  kv(info, "Версия", (cur.commit || "—").slice(0, 10) + (cur.updated_at ? " · обновлено " + cur.updated_at : ""));
  if (u.latest) kv(info, "Новейшая", u.latest.commit.slice(0, 10) + " · " + (u.latest.date || "").slice(0, 10));
  msg.textContent = u.message || "";
  btn.hidden = !u.can_apply;
}
$("updCheck").addEventListener("click", checkUpdates);
$("updApply").addEventListener("click", async () => {
  if (!confirm("Обновить J.A.R.V.I.S.? Он закроется, скачает новую версию и запустится сам. Ваши данные не трогаются.")) return;
  try { const r = await post("/api/update/apply", {}); toast(r.message); } catch (e) { toast(e.message); }
});
$("aiModelSave").addEventListener("click", async () => {
  try {
    await post("/api/ai/model", { model: $("aiModel").value });
    toast("Модель выбрана. Она заработает после перезапуска Jarvis.");
  } catch (e) { toast(e.message); }
});
$("restartBtn").addEventListener("click", async () => {
  if (!confirm("Перезапустить J.A.R.V.I.S.? Окно закроется и откроется заново через полминуты.")) return;
  try { await post("/api/restart"); toast("Перезапускаюсь…"); } catch (e) { toast(e.message); }
});

const MARKS = { ok: "✓", warn: "!", info: "i" };
async function loadSecurity() {
  const box = $("securityChecks");
  const grantsBox = $("securityGrants");
  let data;
  try { data = await api("/api/security"); } catch (e) {
    box.replaceChildren(el("p", "err", "Не удалось проверить: " + e.message));
    return;
  }
  box.replaceChildren();
  data.checks.forEach((c) => {
    const row = el("div", "check " + c.status);
    row.append(el("span", "mark", MARKS[c.status] || "·"), el("b", "", c.title));
    if (c.detail) row.append(el("span", "detail", c.detail));
    if (c.fix && c.status !== "ok") {
      if (c.key === "log") {
        const btn = el("button", "", "Очистить журнал программы");
        btn.onclick = async () => {
          try { const r = await post("/api/security/clear-logs", {}); toast(r.message); } catch (e) { toast(e.message); }
          loadSecurity();
        };
        row.append(btn);
      } else {
        const fix = el("span", "fix", "Как исправить: ");
        fix.append(el("code", "", c.fix));
        row.append(fix);
      }
    }
    box.append(row);
  });
  grantsBox.replaceChildren();
  if (!data.grants.length) grantsBox.append(el("p", "empty", "Нет — Jarvis спрашивает каждый раз."));
  data.grants.forEach((g) => {
    const row = el("div", "row");
    row.append(el("span", "what", g.label));
    const acts = el("span", "acts");
    const btn = el("button", "", "Отозвать");
    btn.onclick = async () => {
      try { const r = await post("/api/security/revoke", { action: g.action, target: g.target }); toast(r.message); } catch (e) { toast(e.message); }
      loadSecurity();
    };
    acts.append(btn);
    row.append(acts);
    grantsBox.append(row);
  });
}

poll();
const STATIC = ["settings", "voice", "ai", "automation", "apps", "memory", "security"];
setInterval(() => { if (page !== "home" && loaders[page] && !STATIC.includes(page)) loaders[page](); }, 60000);
setInterval(() => { if (page === "music") loaders.music(); }, 4000);


// -- system monitor (stage 9) ---------------------------------------------------
const monHistory = { cpu: [], ram: [], gpu: [], temp: [], net: [], disk: [] };
let monTimer = null;

function sizeText(b) {
  if (b === null || b === undefined) return "—";
  if (b >= 1 << 30) return (b / (1 << 30)).toFixed(1).replace(".0", "") + " ГБ";
  return Math.round(b / (1 << 20)) + " МБ";
}
function rateText(bps) {
  if (bps === null || bps === undefined) return "—";
  const mbit = (bps * 8) / 1e6;
  return mbit >= 10 ? Math.round(mbit) + " Мбит/с" : mbit.toFixed(1) + " Мбит/с";
}
function push(key, v) {
  const h = monHistory[key];
  h.push(v === null || v === undefined ? null : v);
  while (h.length > 60) h.shift();
}
function spark(id, data, max) {
  const c = $(id), g = c.getContext("2d"), w = c.width, h = c.height;
  g.clearRect(0, 0, w, h);
  const vals = data.filter((v) => v !== null);
  if (!vals.length) return;
  const top = max || Math.max(1, ...vals) * 1.15;
  g.beginPath();
  data.forEach((v, i) => {
    if (v === null) return;
    const x = (i / 59) * w, y = h - (Math.min(v, top) / top) * (h - 4) - 2;
    i === 0 || data[i - 1] === null ? g.moveTo(x, y) : g.lineTo(x, y);
  });
  g.strokeStyle = "#5fd7ff"; g.lineWidth = 1.6; g.stroke();
  g.lineTo(w, h); g.lineTo(0, h); g.closePath();
  g.fillStyle = "rgba(95,215,255,.10)"; g.fill();
}
function procRows(box, items, key) {
  box.replaceChildren();
  items.forEach((p) => {
    const row = el("div", "row");
    row.append(el("span", "what", p.name + (p.count > 3 ? ` ×${p.count}` : "")),
      el("span", "when", key === "cpu" ? p.cpu + "%" : sizeText(p.memory)));
    box.append(row);
  });
}
function level(elm, v, warn, bad) {
  elm.classList.toggle("warn", v !== null && v >= warn && v < bad);
  elm.classList.toggle("bad", v !== null && v >= bad);
}

async function refreshMonitor() {
  let d;
  try { d = await api("/api/monitor"); } catch (e) { return; }
  const g = (d.gpus || [])[0] || {};
  const r = d.rates || {};
  const net = r.net_down === null || r.net_down === undefined ? null : (r.net_down + (r.net_up || 0));
  const disk = r.disk_read === null || r.disk_read === undefined ? null : (r.disk_read + (r.disk_write || 0));
  push("cpu", d.cpu); push("ram", d.ram_percent); push("gpu", g.load ?? null);
  push("temp", g.temp ?? null); push("net", net === null ? null : (net * 8) / 1e6);
  push("disk", disk === null ? null : disk / (1 << 20));
  $("gCpu").textContent = Math.round(d.cpu) + "%" + (d.cpu_temp ? ` · ${Math.round(d.cpu_temp)}°` : "");
  $("gCpuSub").textContent = `${d.cores} потоков · ${d.process_count} процессов`;
  $("gRam").textContent = d.ram_percent + "%";
  $("gRamSub").textContent = `${sizeText(d.ram_used)} из ${sizeText(d.ram_total)}`;
  $("gGpu").textContent = g.load !== undefined && g.load !== null ? g.load + "%" : "нет данных";
  $("gGpuSub").textContent = g.name ? `${g.name}${g.vram_used ? ` · ${sizeText(g.vram_used)} из ${sizeText(g.vram_total)}` : ""}` : "";
  $("gTemp").textContent = g.temp !== undefined && g.temp !== null ? g.temp + "°" : "нет данных";
  $("gTempSub").textContent = g.power_w ? `${Math.round(g.power_w)} Вт` : "";
  $("gNet").textContent = rateText(r.net_down);
  $("gNetSub").textContent = "отдача " + rateText(r.net_up);
  $("gDisk").textContent = disk === null ? "—" : sizeText(disk) + "/с";
  $("gDiskSub").textContent = `чтение ${sizeText(r.disk_read)}/с · запись ${sizeText(r.disk_write)}/с`;
  level($("gCpu"), d.cpu, 80, 95); level($("gRam"), d.ram_percent, 85, 93);
  level($("gTemp"), g.temp ?? null, 80, 87);
  spark("sCpu", monHistory.cpu, 100); spark("sRam", monHistory.ram, 100); spark("sGpu", monHistory.gpu, 100);
  spark("sTemp", monHistory.temp, 100); spark("sNet", monHistory.net); spark("sDisk", monHistory.disk);
  procRows($("topMem"), d.top_memory || [], "memory");
  procRows($("topCpu"), d.top_cpu || [], "cpu");
  const box = $("monDisks");
  box.replaceChildren();
  (d.disks || []).forEach((x) => {
    const row = el("div", "row");
    row.append(el("span", "what", `Диск ${x.mount.replace("\\", "")}`),
      el("span", "when", `свободно ${sizeText(x.free)} из ${sizeText(x.total)}`));
    level(row, x.percent, 85, 95);
    box.append(row);
  });
  if (d.battery !== null && d.battery !== undefined) {
    const row = el("div", "row");
    row.append(el("span", "what", "Батарея"), el("span", "when", d.battery + "%" + (d.plugged ? " · зарядка" : "")));
    box.append(row);
  }
  const days = Math.floor(d.uptime_hours / 24), hours = Math.round(d.uptime_hours % 24);
  $("monUptime").textContent = "работает без перезагрузки " + (days ? `${days} дн ${hours} ч` : `${hours} ч`);
}
function stopMonitor() { if (monTimer) { clearInterval(monTimer); monTimer = null; } }
loaders.monitor = () => {
  stopMonitor();
  refreshMonitor();
  monTimer = setInterval(() => { if (!document.hidden) refreshMonitor(); }, 2000);
};
$("speedBtn").addEventListener("click", async () => {
  const b = $("speedBtn");
  b.disabled = true; $("speedOut").textContent = "Меряю, секунд десять…";
  try {
    const r = await api("/api/speedtest", { method: "POST" });
    $("speedOut").textContent = r.mbit ? `Загрузка около ${Math.round(r.mbit)} Мбит/с` : "Сервер теста не ответил";
  } catch (e) { $("speedOut").textContent = e.message; }
  b.disabled = false;
});

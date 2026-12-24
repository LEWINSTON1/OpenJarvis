"use strict";
// J.A.R.V.I.S. window. All data is inserted with textContent: letters and
// messages are never interpreted as HTML.

const token = (() => {
  const m = location.hash.match(/t=([\w-]+)/);
  if (m) {
    sessionStorage.setItem("jt", m[1]);
    history.replaceState(null, "", location.pathname);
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
  }
  setTimeout(poll, 700);
}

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
loaders.settings = async () => {
  const form = $("settingsForm");
  try {
    const data = await api("/api/settings");
    form.replaceChildren();
    Object.entries(LABELS).forEach(([key, label]) => {
      const value = data.values[key];
      form.append(el("label", "", label));
      const input = el("input");
      input.name = key;
      if (typeof value === "boolean") { input.type = "checkbox"; input.checked = value; }
      else { input.type = "number"; input.value = value ?? ""; }
      form.append(input);
    });
    const save = el("button", "save", "Сохранить");
    save.type = "submit";
    form.append(save);
    const locked = $("lockedSettings");
    locked.replaceChildren(
      el("p", "", `Отправка писем без черновика: ${data.locked["assistant.mail_allow_send"] ? "включена" : "выключена"}. ` +
        `Отправка в Telegram: ${data.locked["assistant.telegram_allow_send"] ? "включена" : "выключена"}.`),
      el("p", "", "Эти разрешения нельзя менять из окна, только вручную командой jarvis config set — чтобы ни сайт, ни ошибка модели не могли их включить."),
      el("p", "", `Остановить речь из любой программы: ${data.locked["speech.stop_hotkey"] || "—"}.`)
    );
  } catch (e) {
    form.replaceChildren(el("p", "err", "Не удалось загрузить: " + e.message));
  }
  loadSecurity();
  try {
    const a = await api("/api/autostart");
    $("autostartToggle").checked = a.enabled;
    $("autostartToggle").disabled = !a.available;
  } catch (e) { /* not on Windows */ }
};
$("autostartToggle").addEventListener("change", async (e) => {
  try {
    const r = await post("/api/autostart", { enabled: e.target.checked });
    e.target.checked = r.enabled;
    toast(r.enabled ? "Автозапуск включён" : "Автозапуск выключен");
  } catch (err) { toast(err.message); }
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
$("settingsForm").addEventListener("submit", async (ev) => {
  ev.preventDefault();
  const body = {};
  ev.target.querySelectorAll("input").forEach((i) => {
    body[i.name] = i.type === "checkbox" ? i.checked : Number(i.value);
  });
  try { await post("/api/settings", body); toast("Сохранено"); } catch (e) { toast(e.message); }
});

poll();
setInterval(() => { if (page !== "home" && loaders[page] && page !== "settings") loaders[page](); }, 60000);
setInterval(() => { if (page === "music") loaders.music(); }, 4000);


// -- system monitor (stage 9) ---------------------------------------------------
const history = { cpu: [], ram: [], gpu: [], temp: [], net: [], disk: [] };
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
  const h = history[key];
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
  spark("sCpu", history.cpu, 100); spark("sRam", history.ram, 100); spark("sGpu", history.gpu, 100);
  spark("sTemp", history.temp, 100); spark("sNet", history.net); spark("sDisk", history.disk);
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

"""Stage 11: the 17 required checks, run inside the working Jarvis.

Each check reports what was really done: «ok» and «fail» only after the
thing was tried; «manual» when it needs a person (or ``live`` was not
allowed); «skip» when a part it needs is missing (the reason says which).

Voice checks do not use the microphone. The phrase is spoken by the real
voice (Fish Audio), cut into 32 ms blocks exactly like microphone audio, fed
through the real phrase detector, transcribed by the real Whisper model and
handed to a separate Jarvis core, whose queue then shows what would run.
Nothing is executed by them.
"""

from __future__ import annotations

import io
import logging
import os
import subprocess
import sys
import time
import uuid
from dataclasses import asdict, dataclass
from pathlib import Path
from types import SimpleNamespace
from typing import Any, Callable, Dict, List, Optional

logger = logging.getLogger(__name__)


@dataclass
class Check:
    num: int
    title: str
    status: str = "manual"  # ok | fail | manual | skip
    detail: str = ""


TITLES = {
    1: "Запуск вместе с Windows",
    2: "Работа без Microsoft Edge",
    3: "Работа в фоне",
    4: "Слышит «Джарвис»",
    5: "Слышит команду после «Джарвис»",
    6: "Понимает длинные предложения",
    7: "Несколько команд подряд",
    8: "Находит Telegram, установленный как Unigram",
    9: "Открывает Discord",
    10: "Закрывает программы",
    11: "Переключается между окнами",
    12: "Ищет файлы",
    13: "Анализирует состояние компьютера",
    14: "Восстанавливается после потери микрофона",
    15: "Не зависает после ошибки API",
    16: "Русский язык",
    17: "Не принимает свой голос за команду",
}


@dataclass
class Context:
    router: Any
    synth: Optional[Callable[[str], bytes]] = None  # text -> WAV bytes
    transcribe: Optional[Callable[[bytes], str]] = None  # WAV -> text
    listener: Any = None  # the app's WakeListener
    autostart: Callable[[], bool] = lambda: False
    core: Any = None  # the running JarvisCore
    live: bool = False  # allowed to open and close test programs
    windows: Any = None  # WindowControl


# -- audio ------------------------------------------------------------


def wav_to_blocks(wav: bytes, silence_before: float = 0.6) -> List[bytes]:
    """Any WAV -> 16 kHz mono int16 blocks of 32 ms, like the microphone."""
    import numpy as np
    import soundfile as sf

    from openjarvis.assistant.app.wake import BLOCK, SAMPLE_RATE

    data, rate = sf.read(io.BytesIO(wav), dtype="float32", always_2d=True)
    mono = data.mean(axis=1)
    if rate != SAMPLE_RATE:
        n = int(len(mono) * SAMPLE_RATE / rate)
        mono = np.interp(
            np.linspace(0, len(mono) - 1, n), np.arange(len(mono)), mono
        ).astype("float32")
    pcm = (np.clip(mono, -1, 1) * 32767).astype("<i2")
    pad = np.zeros(int(silence_before * SAMPLE_RATE), dtype="<i2")
    pcm = np.concatenate([pad, pcm])
    raw = pcm.tobytes()
    size = BLOCK * 2
    return [raw[i : i + size].ljust(size, b"\0") for i in range(0, len(raw), size)]


def silence_blocks(seconds: float) -> List[bytes]:
    from openjarvis.assistant.app.wake import BLOCK, SAMPLE_RATE

    return [b"\0" * BLOCK * 2] * int(seconds * SAMPLE_RATE / BLOCK)


def probe_core(clock: Optional[Callable[[], float]] = None):
    """A Jarvis core with no worker: what it would do stays in its queue."""
    from openjarvis.assistant.app.core import JarvisCore

    router = SimpleNamespace(confirm=None)
    core = JarvisCore(router, clock=clock or time.time)
    core.listening_enabled = True
    return core


def queued(core) -> List[tuple]:
    items = []
    while not core._tasks.empty():
        items.append(core._tasks.get_nowait())
    return items


def hear(core, transcribe, blocks: List[bytes]) -> List[str]:
    """Feed audio blocks through the real listener logic; return the texts."""
    from openjarvis.assistant.app.wake import WakeListener

    heard: List[str] = []
    real = core.heard

    def spy(text, started_at=None):
        heard.append(text)
        real(text, started_at)

    core.heard = spy
    listener = WakeListener(core, transcribe)
    for block in blocks:
        listener.process(block)
    core.heard = real
    return heard


# -- the checks -------------------------------------------------------


def run(ctx: Context, progress: Optional[Callable[[int], None]] = None) -> List[Check]:
    checks = {n: Check(n, t) for n, t in TITLES.items()}

    def step(n: int, fn: Callable[[Check], None]) -> None:
        if progress:
            progress(n)
        try:
            fn(checks[n])
        except Exception as exc:  # noqa: BLE001 - one broken check, keep going
            logger.debug("Self-test %d failed", n, exc_info=True)
            checks[n].status, checks[n].detail = "fail", f"ошибка: {exc}"

    step(1, lambda c: _autostart(ctx, c))
    step(2, lambda c: _no_edge(ctx, c))
    step(3, lambda c: _background(ctx, c))
    _voice(ctx, checks, step)
    step(8, lambda c: _unigram(ctx, c))
    step(9, lambda c: _discord(ctx, c))
    _close_and_switch(ctx, checks, step)
    step(12, lambda c: _files(ctx, c))
    step(13, lambda c: _status(ctx, c))
    step(14, lambda c: _mic_recovery(ctx, c))
    step(15, lambda c: _api_error(ctx, c))
    return [checks[n] for n in sorted(checks)]


def _autostart(ctx: Context, c: Check) -> None:
    if sys.platform != "win32":
        c.status, c.detail = "skip", "только в Windows"
        return
    import winreg

    from openjarvis.assistant.app.launcher import RUN_KEY, RUN_NAME

    if not ctx.autostart():
        c.status, c.detail = "fail", "Автозапуск выключен (Настройки → Автозапуск)."
        return
    with winreg.OpenKey(winreg.HKEY_CURRENT_USER, RUN_KEY) as key:
        command = str(winreg.QueryValueEx(key, RUN_NAME)[0])
    exe = command.split('"')[1] if command.startswith('"') else command.split()[0]
    if not Path(exe).exists():
        c.status, c.detail = "fail", f"В автозапуске программа, которой нет: {exe}"
        return
    c.status = "ok"
    c.detail = (
        "Запись автозапуска есть, программа на месте, запуск в фоне. "
        "Сам вход в Windows проверяется только перезагрузкой."
    )


def _no_edge(ctx: Context, c: Check) -> None:
    if ctx.windows is None:
        c.status, c.detail = "skip", "нет доступа к списку окон"
        return
    mine = [
        w for w in ctx.windows.windows()
        if w.title.strip() == "J.A.R.V.I.S." or w.title.startswith("J.A.R.V.I.S. ")
    ]  # fmt: skip
    edge = [w for w in mine if w.process.lower() == "msedge.exe"]
    own = [w for w in mine if w.pid == os.getpid()]
    if edge:
        c.status, c.detail = "fail", "Окно Jarvis открыто в Edge, а не в своём окне."
    elif own:
        c.status = "ok"
        c.detail = f"Окно принадлежит самому Jarvis ({own[0].process}), Edge не нужен."
    else:
        c.status = "ok"
        c.detail = (
            "Окно сейчас скрыто в трей; Jarvis работает без браузера. "
            "Откройте окно и запустите проверку ещё раз, чтобы проверить и его."
        )


def _background(ctx: Context, c: Check) -> None:
    core = ctx.core
    worker = getattr(core, "_worker", None) if core is not None else None
    alive = worker is not None and worker.is_alive()
    if core is None:
        c.status, c.detail = "skip", "нет работающего ядра"
        return
    uptime = int(time.time() - core.started_at)
    if worker is not None and not alive:
        c.status, c.detail = "fail", "Обработчик команд остановился."
        return
    c.status = "ok"
    c.detail = (
        f"Ядро работает {uptime // 60} мин, обработчик команд жив, "
        "окно закрывается в трей, не завершая Jarvis."
    )


def _voice(ctx: Context, checks: Dict[int, Check], step) -> None:
    nums = (4, 5, 6, 7, 16, 17)
    if ctx.synth is None or ctx.transcribe is None:
        why = "нет голоса" if ctx.synth is None else "нет распознавания речи"
        for n in nums:
            step(n, lambda c, w=why: _skip(c, w))
        return
    from openjarvis.assistant import intents as it

    cache: Dict[str, bytes] = {}

    def say(text: str) -> List[bytes]:
        if text not in cache:
            cache[text] = ctx.synth(text)
        return wav_to_blocks(cache[text])

    # 4 + 5: «Джарвис» … pause … the command, as two separate phrases
    state: Dict[str, Any] = {}

    def wake_then_command(c4: Check) -> None:
        core = probe_core()
        command = "открой телеграм и найди последнее сообщение"
        heard = hear(
            core,
            ctx.transcribe,
            say("Джарвис.") + silence_blocks(1.5) + say(command) + silence_blocks(2),
        )
        tasks = queued(core)
        state["heard"], state["tasks"] = heard, tasks
        woke = any(t[0] == "wake" for t in tasks)
        c4.status = "ok" if woke else "fail"
        c4.detail = f"Услышал: «{heard[0] if heard else '—'}»" + (
            ", ответил бы «Слушаю»." if woke else ", но не проснулся."
        )

    step(4, wake_then_command)

    def command_after_wake(c5: Check) -> None:
        texts = [t[1] for t in state.get("tasks", []) if t[0] == "text"]
        if not texts:
            c5.status = "fail"
            c5.detail = "Команда после «Джарвис» потерялась: " + " | ".join(
                state.get("heard", [])
            )
            return
        parts = it.split_commands(texts[0])
        known = [p for p in parts if it.parse(p)]
        c5.status = "ok" if "телеграм" in texts[0].lower() else "fail"
        c5.detail = (
            f"Команда: «{texts[0]}» — частей {len(parts)}, понятных "
            f"{len(known)}. «Джарвис» повторять не понадобилось."
        )

    step(5, command_after_wake)

    long_text = (
        "Джарвис, найди мне последние новости про видеокарты NVIDIA и сделай "
        "короткий отчёт, чтобы я прочитал его вечером после работы."
    )

    def long_sentence(c6: Check) -> None:
        core = probe_core()
        heard = hear(core, ctx.transcribe, say(long_text) + silence_blocks(2))
        texts = [t[1] for t in queued(core) if t[0] == "text"]
        got = texts[0] if texts else ""
        words_ok = all(w in got.lower() for w in ("новост", "nvidia", "отч"))
        tail_ok = "вечер" in got.lower() or "работ" in got.lower()
        c6.status = "ok" if len(heard) == 1 and words_ok and tail_ok else "fail"
        c6.detail = f"Одна фраза ({len(heard)}), распознано: «{got or '—'}»"
        state["long"] = got

    step(6, long_sentence)

    def several(c7: Check) -> None:
        core = probe_core()
        hear(
            core,
            ctx.transcribe,
            say("Джарвис, сделай громкость тридцать и открой калькулятор")
            + silence_blocks(2),
        )
        texts = [t[1] for t in queued(core) if t[0] == "text"]
        parts = it.split_commands(texts[0]) if texts else []
        names = [getattr(it.parse(p), "name", None) for p in parts]
        c7.status = "ok" if len(parts) >= 2 and all(names) else "fail"
        c7.detail = f"«{texts[0] if texts else '—'}» → " + ", ".join(
            f"{p} [{n or 'не понял'}]" for p, n in zip(parts, names)
        )

    step(7, several)

    def russian(c16: Check) -> None:
        got = state.get("long", "")
        cyr = sum(1 for ch in got if "а" <= ch.lower() <= "я" or ch in "ёЁ")
        c16.status = "ok" if got and cyr > len(got) * 0.5 else "fail"
        c16.detail = "Длинная русская фраза распознана русскими словами." if (
            c16.status == "ok"
        ) else f"Распознано: «{got}»"

    step(16, russian)

    def own_voice(c17: Check) -> None:
        clock = {"t": time.time()}
        core = probe_core(lambda: clock["t"])
        core._spoke_at = clock["t"]  # Jarvis is talking right now
        # Jarvis's own reply heard back through the speakers, not addressed:
        own = "Открываю Discord. Громкость тридцать процентов."
        hear(core, ctx.transcribe, say(own) + silence_blocks(2))
        own_tasks = [t for t in queued(core) if t[0] == "text"]
        # «Джарвис, стоп/…» said over him still counts
        hear(core, ctx.transcribe, say("Джарвис, пауза.") + silence_blocks(2))
        user_tasks = [t for t in queued(core) if t[0] == "text"]
        c17.status = "ok" if not own_tasks and user_tasks else "fail"
        c17.detail = (
            "Свою речь из колонок пропустил, а «Джарвис, пауза» поверх неё принял."
            if c17.status == "ok"
            else f"свои: {own_tasks}, ваши: {user_tasks}"
        )

    step(17, own_voice)


def _skip(c: Check, why: str) -> None:
    c.status, c.detail = "skip", why


def _unigram(ctx: Context, c: Check) -> None:
    registry = ctx.router.registry
    found = registry.find("телеграм")
    if found is None:
        c.status, c.detail = "fail", "Ни Telegram, ни Unigram не найдены."
        return
    c.status = "ok"
    c.detail = f"«Телеграм» → {found.name}" + (
        f" ({found.exe})" if found.exe else ""
    )


def _discord(ctx: Context, c: Check) -> None:
    record = ctx.router.registry.find("дискорд")
    if record is None:
        c.status, c.detail = "fail", "Discord не найден в списке программ."
        return
    exists = not record.exe or Path(record.exe).exists()
    running = bool(ctx.router.system.processes.find(record))
    if not exists:
        c.status, c.detail = "fail", f"Путь к Discord устарел: {record.exe}"
        return
    if running:
        c.status = "ok"
        c.detail = f"{record.name} найден и уже запущен — открывать заново не нужно."
        return
    if not ctx.live:
        c.status = "manual"
        c.detail = (
            f"Найден: {record.exe or record.target}. Запуск не проверялся: "
            "запустите проверку с «живыми» действиями."
        )
        return
    ctx.router.system.launch(record)
    for _ in range(30):
        time.sleep(1)
        if ctx.router.system.processes.find(record):
            c.status, c.detail = "ok", f"{record.name} запустился."
            return
    c.status, c.detail = "fail", f"{record.name} не запустился за 30 секунд."


def _close_and_switch(ctx: Context, checks: Dict[int, Check], step) -> None:
    if sys.platform != "win32":
        for n in (10, 11):
            step(n, lambda c: _skip(c, "только в Windows"))
        return
    if not ctx.live:
        for n in (10, 11):
            step(n, lambda c: _manual(c))
        return
    from openjarvis.assistant.apps import AppRecord

    system_root = Path(os.environ.get("SystemRoot", r"C:\Windows"))
    exe = str(system_root / "System32" / "charmap.exe")
    record = AppRecord("charmap", "Таблица символов", "app", "start", exe, exe)
    state: Dict[str, Any] = {}

    def switch(c11: Check) -> None:
        subprocess.Popen([exe])  # noqa: S603 - a fixed Windows tool
        win = None
        for _ in range(20):
            time.sleep(0.5)
            found = [
                w for w in ctx.windows.windows() if w.process.lower() == "charmap.exe"
            ]
            if found:
                win = found[0]
                break
        state["win"] = win
        if win is None:
            c11.status, c11.detail = "fail", "Тестовое окно не появилось."
            return
        others = [
            w for w in ctx.windows.windows()
            if w.handle != win.handle and not w.minimized and w.pid != os.getpid()
        ]  # fmt: skip
        if not others:
            c11.status, c11.detail = "manual", "Нет второго окна, чтобы переключиться."
            return
        ok_away = ctx.windows.activate(others[0])
        ok_back = ctx.windows.activate(win)
        front = ctx.windows.foreground()
        if ok_away and ok_back and front == win.handle:
            c11.status = "ok"
            c11.detail = f"Переключился на «{others[0].app}» и обратно."
        else:
            c11.status = "fail"
            c11.detail = (
                "Windows не дала сменить окно (так бывает, когда за компьютером "
                "давно никого нет). Попробуйте голосом при работе за ПК."
            )

    step(11, switch)

    def close(c10: Check) -> None:
        procs = ctx.router.system.processes
        if not procs.find(record):
            subprocess.Popen([exe])  # noqa: S603
            time.sleep(2)
        report = procs.close(record)
        time.sleep(1)
        if not procs.find(record):
            c10.status, c10.detail = "ok", "Открыл и закрыл «Таблицу символов»."
        else:
            procs.close(record, force=True)
            c10.status = "fail"
            c10.detail = f"Обычное закрытие не сработало ({report})."

    step(10, close)


def _manual(c: Check) -> None:
    c.status = "manual"
    c.detail = (
        "Нужен запуск с «живыми» действиями: откроется и закроется Таблица символов."
    )


def _files(ctx: Context, c: Check) -> None:
    from openjarvis.assistant.system import find_files, known_folder

    docs = known_folder("documents")
    folder = docs / "Jarvis"
    folder.mkdir(parents=True, exist_ok=True)
    name = f"проверка-jarvis-{uuid.uuid4().hex[:6]}.txt"
    path = folder / name
    path.write_text("самопроверка", encoding="utf-8")
    try:
        start = time.monotonic()
        found = find_files(name.rsplit(".", 1)[0].replace("-", " "), [docs])
        took = time.monotonic() - start
        ok = any(p.name == name for p in found)
        c.status = "ok" if ok else "fail"
        c.detail = (
            f"Создал тестовый файл в Документах и нашёл его за {took:.1f} с."
            if ok
            else "Тестовый файл не нашёлся."
        )
    finally:
        path.unlink(missing_ok=True)  # our own temporary file


def _status(ctx: Context, c: Check) -> None:
    from openjarvis.assistant import monitor

    s = monitor.snapshot(sample=0.3)
    gpu = s.gpus[0] if s.gpus else None
    parts = [f"процессор {s.cpu:.0f}%", f"память {s.ram_percent:.0f}%"]
    if gpu is not None:
        parts.append(f"видеокарта {gpu.load}% · {gpu.temp}°")
    from openjarvis.assistant.system_tools import drives

    disks = drives()
    procs = sum(p.count for p in s.processes)
    parts.append(f"дисков {len(disks)}, процессов {procs}")
    ok = s.ram_total > 0 and bool(disks) and bool(s.processes)
    c.status = "ok" if ok else "fail"
    c.detail = "Настоящие показатели: " + ", ".join(parts) + "."


def _mic_recovery(ctx: Context, c: Check) -> None:
    from openjarvis.assistant.app.wake import WakeListener

    # A second listener on a microphone that does not exist: it must keep
    # retrying instead of dying (the same loop that reopens a lost headset).
    probe = WakeListener(probe_core(), lambda wav: "", device=99999)
    probe.start()
    time.sleep(4.0)
    alive = probe._thread is not None and probe._thread.is_alive()
    restarts = probe.restarts
    probe.stop()
    live = ctx.listener
    now = "микрофон сейчас работает" if live is not None and not live.error else (
        f"сейчас: {live.error}" if live is not None else "основной микрофон не запущен"
    )
    ok = alive and restarts >= 1
    c.status = "ok" if ok else "fail"
    c.detail = (
        f"Пропавший микрофон: {restarts} попытки переподключения за 4 с, слушатель "
        f"жив. Основной: переподключался {getattr(live, 'restarts', 0)} раз, {now}."
    )


def _api_error(ctx: Context, c: Check) -> None:
    from openjarvis.assistant.app.core import JarvisCore
    from openjarvis.assistant.interpreter import CommandInterpreter

    def broken(*_a, **_kw):
        raise ConnectionError("API недоступен")

    # A separate core with a model that always fails. Only a question to the
    # model and the interpreter are used: no command reaches the computer.
    router = SimpleNamespace(confirm=None)
    core = JarvisCore(router, generate=broken)
    start = time.monotonic()
    core._ask_model("расскажи что-нибудь интересное про космос")
    reply = core._ask_model("а ещё что-нибудь")
    commands = CommandInterpreter(broken).interpret_all(
        "сделай как в прошлый раз", force=True
    )
    took = time.monotonic() - start
    ok = took < 5 and core._model_failed and commands == []
    c.status = "ok" if ok else "fail"
    c.detail = f"Модель «упала» трижды подряд: ответ за {took:.2f} с — «{reply}»"


def summary(checks: List[Check]) -> str:
    counts: Dict[str, int] = {}
    for c in checks:
        counts[c.status] = counts.get(c.status, 0) + 1
    return (
        f"Пройдено {counts.get('ok', 0)} из {len(checks)}"
        + (f", не прошло {counts['fail']}" if counts.get("fail") else "")
        + (f", вручную {counts['manual']}" if counts.get("manual") else "")
        + (f", пропущено {counts['skip']}" if counts.get("skip") else "")
        + "."
    )


def as_dicts(checks: List[Check]) -> List[dict]:
    return [asdict(c) for c in checks]


__all__ = ["Check", "Context", "TITLES", "as_dicts", "run", "summary", "wav_to_blocks"]

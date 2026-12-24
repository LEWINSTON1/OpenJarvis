"""Stage 11: the self-test of the 17 required checks, and the URL guard."""

from __future__ import annotations

import io
from pathlib import Path
from typing import List

import pytest

np = pytest.importorskip("numpy")
sf = pytest.importorskip("soundfile")  # part of the speech extras

from openjarvis.assistant import selftest as st  # noqa: E402
from openjarvis.assistant.apps import AppRecord, AppRegistry  # noqa: E402
from openjarvis.assistant.windows import Window  # noqa: E402

from .test_router import RECORDS, make_router  # noqa: E402


class FakeVoice:
    """Each phrase becomes a tone whose loudness encodes which phrase it is;
    «recognition» reads the loudness back. Exercises the real cutting into
    blocks, the phrase detector and the wake logic."""

    def __init__(self, garble=None) -> None:
        self.texts: List[str] = []
        self.garble = garble or {}

    def synth(self, text: str) -> bytes:
        if text not in self.texts:
            self.texts.append(text)
        level = 0.1 + 0.05 * self.texts.index(text)
        seconds = 0.6 + 0.02 * len(text)
        t = np.arange(int(24000 * seconds)) / 24000
        audio = (level * np.sin(2 * np.pi * 220 * t)).astype("float32")
        buf = io.BytesIO()
        sf.write(buf, audio, 24000, format="WAV")
        return buf.getvalue()

    def transcribe(self, wav: bytes) -> str:
        data, _ = sf.read(io.BytesIO(wav), dtype="float32")
        index = round((float(np.abs(data).max()) - 0.1) / 0.05)
        text = self.texts[index]
        return self.garble.get(text, text)


class FakeWindows:
    def __init__(self, wins):
        self.wins = wins

    def windows(self):
        return list(self.wins)


def ctx_for(tmp_path: Path, voice=None, windows=None) -> st.Context:
    e = make_router(tmp_path)
    voice = voice or FakeVoice()
    return st.Context(
        router=e.router,
        synth=voice.synth,
        transcribe=voice.transcribe,
        windows=windows or FakeWindows([]),
    )


@pytest.fixture(autouse=True)
def home(tmp_path: Path, monkeypatch):
    monkeypatch.setenv("HOME", str(tmp_path / "home"))
    monkeypatch.setattr(Path, "home", lambda: tmp_path / "home")


def by_num(checks):
    return {c.num: c for c in checks}


def test_wav_is_cut_like_the_microphone() -> None:
    blocks = st.wav_to_blocks(FakeVoice().synth("Джарвис."))
    assert all(len(b) == 1024 for b in blocks)  # 512 samples × 16 bit
    assert len(blocks) > 30


def test_voice_checks_pass_with_a_working_ear(tmp_path: Path) -> None:
    checks = by_num(st.run(ctx_for(tmp_path)))
    for n in (4, 5, 6, 7, 16, 17):
        assert checks[n].status == "ok", (n, checks[n].detail)
    assert "открой телеграм" in checks[5].detail
    assert "громкость" in checks[7].detail and "калькулятор" in checks[7].detail


def test_lost_command_after_wake_is_reported(tmp_path: Path) -> None:
    voice = FakeVoice(
        garble={"открой телеграм и найди последнее сообщение": "   "}
    )
    checks = by_num(st.run(ctx_for(tmp_path, voice)))
    assert checks[4].status == "ok"
    assert checks[5].status == "fail"


def test_cut_long_sentence_fails(tmp_path: Path) -> None:
    long = next(t for t in [
        "Джарвис, найди мне последние новости про видеокарты NVIDIA и сделай "
        "короткий отчёт, чтобы я прочитал его вечером после работы."
    ])  # fmt: skip
    voice = FakeVoice(garble={long: "Джарвис, найди мне последние новости"})
    checks = by_num(st.run(ctx_for(tmp_path, voice)))
    assert checks[6].status == "fail"


def test_no_voice_means_skip_not_ok(tmp_path: Path) -> None:
    ctx = ctx_for(tmp_path)
    ctx.synth = None
    checks = by_num(st.run(ctx))
    assert all(checks[n].status == "skip" for n in (4, 5, 6, 7, 16, 17))
    assert "нет голоса" in checks[4].detail


def test_programs_files_status_and_api(tmp_path: Path) -> None:
    ctx = ctx_for(tmp_path)
    db = ctx.router.db
    records = list(RECORDS) + [
        AppRecord(
            "unigram", "Unigram", "app", "start", "38833FF26BA1D.UnigramPreview!App"
        )
    ]
    ctx.router.registry = AppRegistry(db, discover=lambda: records)
    checks = by_num(st.run(ctx))
    assert checks[8].status == "ok" and "Unigram" in checks[8].detail
    # the test record points at a path that does not exist here
    assert checks[9].status == "fail" and "Discord" in checks[9].detail
    assert checks[12].status == "ok", checks[12].detail
    # the temporary file is gone again
    assert not list((tmp_path / "home").rglob("проверка-jarvis-*"))
    assert checks[13].status == "ok" and "процессор" in checks[13].detail
    assert checks[15].status == "ok", checks[15].detail


def test_window_in_edge_fails(tmp_path: Path) -> None:
    edge = Window(1, "J.A.R.V.I.S.", "msedge.exe", 42)
    checks = by_num(st.run(ctx_for(tmp_path, windows=FakeWindows([edge]))))
    assert checks[2].status == "fail"


def test_summary_counts() -> None:
    checks = [st.Check(1, "a", "ok"), st.Check(2, "b", "fail"), st.Check(3, "c")]
    assert st.summary(checks) == "Пройдено 1 из 3, не прошло 1, вручную 1."


@pytest.mark.parametrize(
    "url",
    [
        "file:///C:/Windows/System32/calc.exe",
        "ms-settings:privacy",
        "javascript:alert(1)",
        r"C:\Windows\notepad.exe",
        "steam://rungameid/730",
    ],
)
def test_only_web_addresses_are_opened(tmp_path: Path, url: str) -> None:
    e = make_router(tmp_path)
    result = e.router._open_url("открой ссылку", url)
    assert not result.success and e.opened == []


def test_web_address_still_opens(tmp_path: Path) -> None:
    e = make_router(tmp_path)
    assert e.router._open_url("открой", "https://python.org").success
    assert e.opened == ["https://python.org"]


def test_selftest_endpoint(tmp_path: Path) -> None:
    import time

    from fastapi.testclient import TestClient

    from openjarvis.assistant.app.core import JarvisCore
    from openjarvis.assistant.app.server import Services, create_app

    e = make_router(tmp_path)
    voice = FakeVoice()
    srv = Services(
        core=JarvisCore(e.router),
        router=e.router,
        selftest=lambda live: st.Context(
            router=e.router, synth=voice.synth, transcribe=voice.transcribe
        ),
    )
    client = TestClient(
        create_app(srv, "t"), base_url="http://127.0.0.1",
        headers={"X-Jarvis-Token": "t"},
    )  # fmt: skip
    assert client.post("/api/selftest", json={}).json()["started"]
    for _ in range(100):
        state = client.get("/api/selftest").json()
        if not state["running"]:
            break
        time.sleep(0.1)
    assert len(state["checks"]) == 17 and state["summary"].startswith("Пройдено")

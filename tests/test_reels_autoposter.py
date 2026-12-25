"""Tests for examples/reels_autoposter."""

from __future__ import annotations

import importlib.util
import json
import shutil
import subprocess
from pathlib import Path

import pytest

SCRIPT = Path(__file__).parents[1] / "examples/reels_autoposter/reels_autoposter.py"
spec = importlib.util.spec_from_file_location("reels_autoposter", SCRIPT)
reels = importlib.util.module_from_spec(spec)
spec.loader.exec_module(reels)


def add(root: Path, name: str, status: str = "ready") -> Path:
    queue = root / "queue"
    queue.mkdir(exist_ok=True)
    (queue / f"{name}.mp4").write_bytes(b"video")
    path = queue / f"{name}.json"
    reels.save(path, {"status": status, "caption": "текст", "thumb_offset": 7})
    return path


def status(path: Path) -> str:
    return json.loads(path.read_text(encoding="utf-8"))["status"]


@pytest.fixture
def api(monkeypatch):
    """Answer like the Graph API; tests change `replies` to inject failures."""
    calls, replies = (
        [],
        {
            "content_publishing_limit": {
                "data": [{"config": {"quota_total": 50}, "quota_usage": 1}]
            },
            "/media": {"id": "c1", "uri": "https://rupload.facebook.com/x/c1"},
            "rupload": {"success": True},
            "/c1": {"status_code": "FINISHED"},
            "media_publish": {"id": "m1"},
        },
    )

    def fake(url, headers, data=None, timeout=60):
        body = data.read() if hasattr(data, "read") else data
        calls.append((url, headers, body))
        path = url.split("?")[0]
        key = (
            "rupload"
            if "rupload" in path
            else next(k for k in replies if path.endswith(k))
        )
        if isinstance(replies[key], Exception):
            raise replies[key]
        return replies[key]

    monkeypatch.setattr(reels, "request", fake)
    return calls, replies


def client():
    return reels.Instagram("42", "secret", "v1.0")


def test_publishes_one_clip_in_order(tmp_path, api):
    second, first = add(tmp_path, "002"), add(tmp_path, "001")
    assert reels.publish_next(tmp_path, client) == 0
    assert (status(first), status(second)) == ("published", "ready")
    calls, _ = api
    upload = next(c for c in calls if "rupload" in c[0])
    assert upload[2] == b"video" and upload[1]["file_size"] == "5"
    assert all("secret" not in url for url, _, _ in calls)


def test_ambiguous_publish_is_not_retried(tmp_path, api):
    path = add(tmp_path, "001")
    api[1]["media_publish"] = reels.ReelsError("timeout")
    with pytest.raises(reels.ReelsError):
        reels.publish_next(tmp_path, client)
    assert status(path) == "publishing"
    before = len(api[0])
    assert reels.publish_next(tmp_path, client) == 1
    assert len(api[0]) == before


@pytest.mark.parametrize(
    ("key", "reply"),
    [
        ("/c1", {"status_code": "ERROR"}),
        ("rupload", reels.ReelsError("down")),
        ("/media", {"id": "c1", "uri": "https://example.com/x"}),
        (
            "content_publishing_limit",
            {"data": [{"config": {"quota_total": 50}, "quota_usage": 50}]},
        ),
    ],
)
def test_failure_before_publish_keeps_clip_ready(tmp_path, api, key, reply):
    path = add(tmp_path, "001")
    api[1][key] = reply
    with pytest.raises(reels.ReelsError):
        reels.publish_next(tmp_path, client)
    assert status(path) == "ready"
    assert not any("media_publish" in c[0] or "example.com" in c[0] for c in api[0])


def test_lock_blocks_second_run(tmp_path):
    with reels.lock(tmp_path):
        with pytest.raises(reels.ReelsError):
            with reels.lock(tmp_path):
                pass
    with reels.lock(tmp_path):
        pass


@pytest.mark.skipif(not shutil.which("ffmpeg"), reason="needs ffmpeg")
@pytest.mark.parametrize("audio", [True, False])
def test_prepare_renders_vertical_clip(tmp_path, audio):
    inbox = tmp_path / "inbox"
    inbox.mkdir()
    source = ["-f", "lavfi", "-i", "testsrc=size=320x180:rate=10:duration=3"]
    if audio:
        source += ["-f", "lavfi", "-i", "sine=duration=3"]
    make = ["ffmpeg", "-v", "error", *source]
    subprocess.run([*make, str(inbox / "a.mp4")], check=True)
    cover = ["-f", "lavfi", "-i", "color=red:size=90x160", "-frames:v", "1"]
    subprocess.run(
        ["ffmpeg", "-v", "error", *cover, str(tmp_path / "cover.png")], check=True
    )
    (inbox / "a.txt").write_text("\nОписание #кино", encoding="utf-8")
    assert reels.prepare(tmp_path, None) == 0
    duration, has_audio = reels.probe(tmp_path / "queue/a.mp4")
    assert duration == pytest.approx(3.5, abs=0.15) and has_audio
    meta = json.loads((tmp_path / "queue/a.json").read_text(encoding="utf-8"))
    assert meta["caption"] == "Описание #кино" and meta["thumb_offset"] == 3250


def test_prepare_reports_missing_text(tmp_path, capsys):
    (tmp_path / "inbox").mkdir()
    (tmp_path / "inbox/a.mp4").write_bytes(b"")
    assert reels.prepare(tmp_path, None) == 1
    assert "missing a.txt" in capsys.readouterr().err

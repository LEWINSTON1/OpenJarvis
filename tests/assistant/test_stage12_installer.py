"""Stage 12: the installer's payload and the updater."""

from __future__ import annotations

import io
import json
import subprocess
import sys
import zipfile
from pathlib import Path

import pytest

from openjarvis.assistant.app import updater

ROOT = Path(__file__).resolve().parents[2]


def _commit_json(sha: str) -> dict:
    return {"sha": sha, "commit": {"committer": {"date": "2026-12-24T10:00:00Z"},
                                   "message": "Новое\n\nподробно"}}  # fmt: skip


def installed(tmp_path: Path, commit: str = "a" * 40) -> Path:
    (tmp_path / "install.json").write_text(
        json.dumps(
            {"repo": "o/r", "branch": "b", "commit": commit, "version": "1.0.0"}
        ),
        encoding="utf-8",
    )
    return tmp_path


def test_up_to_date(tmp_path: Path) -> None:
    base = installed(tmp_path)
    state = updater.check(base, get=lambda url: _commit_json("a" * 40))
    assert state["current"]["kind"] == "installed"
    assert not state.get("available") and not state["can_apply"]
    assert "последняя" in state["message"]


def test_new_version_can_be_applied(tmp_path: Path) -> None:
    urls = []
    base = installed(tmp_path)
    state = updater.check(
        base, get=lambda url: urls.append(url) or _commit_json("b" * 40)
    )
    assert urls == ["https://api.github.com/repos/o/r/commits/b"]
    assert state["can_apply"] and state["latest"]["message"] == "Новое"


def test_git_copy_is_never_replaced(tmp_path: Path) -> None:
    base = installed(tmp_path)
    (base / ".git").mkdir()
    state = updater.check(base, get=lambda url: _commit_json("b" * 40))
    assert state["available"] and not state["can_apply"]
    assert "git" in state["message"]
    assert updater.apply(base, "o/r", "b" * 40) == 1


def test_no_install_info_and_offline(tmp_path: Path) -> None:
    assert not updater.check(tmp_path)["can_apply"]

    def offline(url):
        raise OSError("нет сети")

    state = updater.check(installed(tmp_path), get=offline)
    assert not state["can_apply"] and "нет сети" in state["message"]


def test_extract_takes_only_program_parts(tmp_path: Path) -> None:
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w") as z:
        z.writestr("OpenJarvis-abc/pyproject.toml", "[project]")
        z.writestr("OpenJarvis-abc/src/openjarvis/x.py", "x = 1")
        z.writestr("OpenJarvis-abc/frontend/big.js", "skip me")
        z.writestr("OpenJarvis-abc/src/../../evil.txt", "outside")
    archive = tmp_path / "a.zip"
    archive.write_bytes(buf.getvalue())
    out = tmp_path / "out"
    updater.extract(archive, out)
    assert (out / "src/openjarvis/x.py").read_text() == "x = 1"
    assert (out / "pyproject.toml").exists()
    assert not (out / "frontend").exists()
    assert not (tmp_path / "evil.txt").exists()


def test_swap_keeps_the_old_version_aside(tmp_path: Path) -> None:
    base, new, old = tmp_path / "app", tmp_path / "new", tmp_path / "old"
    (base / "src").mkdir(parents=True)
    (base / "src" / "a.py").write_text("old")
    (base / ".venv").mkdir()
    (new / "src").mkdir(parents=True)
    (new / "src" / "a.py").write_text("new")
    updater.swap(base, new, old, parts=["src"])
    assert (base / "src" / "a.py").read_text() == "new"
    assert (old / "src" / "a.py").read_text() == "old"
    assert (base / ".venv").exists()  # the libraries are not part of the swap


def test_helper_runs_standalone(tmp_path: Path) -> None:
    """The updater is copied out and run alone: standard library only."""
    copy = tmp_path / "jarvis_update.py"
    copy.write_text(Path(updater.__file__).read_text(encoding="utf-8"), "utf-8")
    result = subprocess.run(
        [sys.executable, "-I", str(copy), "apply", "--dir", str(tmp_path),
         "--commit", "x"],
        capture_output=True, text=True, timeout=60, input="\n",
    )  # fmt: skip
    assert result.returncode == 1 and "не из установщика" in result.stdout


def test_payload_is_committed_code_only(tmp_path: Path) -> None:
    if not (ROOT / ".git").exists():
        pytest.skip("not a git checkout")
    sys.path.insert(0, str(ROOT / "installer"))
    try:
        import build
    finally:
        sys.path.pop(0)
    info = build.payload("HEAD", "9.9.9", tmp_path / "p")
    out = tmp_path / "p"
    assert (out / "pyproject.toml").exists() and (out / "uv.lock").exists()
    assert (out / "installer" / "bootstrap.ps1").exists()
    assert (out / "installer" / "jarvis.ico").exists()
    assert not (out / "frontend").exists() and not (out / "tests").exists()
    data = json.loads((out / "install.json").read_text(encoding="utf-8"))
    assert data["commit"] == info["commit"] and len(data["commit"]) == 40
    assert data["branch"] and data["repo"] == "LEWINSTON1/OpenJarvis"


def test_installer_script_is_consistent() -> None:
    iss = (ROOT / "installer" / "jarvis.iss").read_text(encoding="utf-8-sig")
    assert "PrivilegesRequired=lowest" in iss  # no administrator rights
    assert 'ValueName: "JarvisAssistant"' in iss  # the app's own autostart name
    assert "openjarvis.assistant.app.launcher --autostart" in iss
    assert "stop-if-ours" in iss  # never stops another copy of Jarvis
    assert "uninsdeletevalue" in iss
    ps = (ROOT / "installer" / "bootstrap.ps1").read_bytes()
    assert ps.startswith(b"\xef\xbb\xbf")  # Windows PowerShell 5.1 reads Russian
    assert b"$args" not in ps  # a PowerShell automatic variable
    text = ps.decode("utf-8-sig")
    assert '"--frozen"' in text and "UTF8Encoding($false)" in text


def test_update_endpoints(tmp_path: Path, monkeypatch) -> None:
    from fastapi.testclient import TestClient

    from openjarvis.assistant.app.core import JarvisCore
    from openjarvis.assistant.app.server import Services, create_app

    from .test_router import make_router

    env = make_router(tmp_path)
    started, quits = [], []
    monkeypatch.setattr(
        updater, "check", lambda: {"can_apply": False, "message": "нет"}
    )
    services = Services(core=JarvisCore(env.router), router=env.router)
    services.quit = lambda: quits.append(1)
    client = TestClient(create_app(services, "t"), base_url="http://127.0.0.1",
                        headers={"X-Jarvis-Token": "t"})  # fmt: skip
    assert client.get("/api/update").json()["message"] == "нет"
    assert client.post("/api/update/apply").status_code == 400
    monkeypatch.setattr(
        updater, "check",
        lambda: {"can_apply": True, "latest": {"commit": "c" * 40}},
    )  # fmt: skip
    monkeypatch.setattr(updater, "start_apply", lambda **kw: started.append(kw))
    assert client.post("/api/update/apply").json()["ok"]
    assert started == [{"commit": "c" * 40}]


def test_only_its_own_copy_is_stopped(tmp_path: Path) -> None:
    mine, other = tmp_path / "JARVIS", tmp_path / "OpenJarvis"
    mine.mkdir()
    other.mkdir()
    assert updater.runs_from({"root": str(mine), "pid": 1}, mine)
    assert not updater.runs_from({"root": str(other), "pid": 1}, mine)
    # no "root" and no such process: never stopped by mistake
    assert not updater.runs_from({"pid": 999999999}, mine)


def test_app_records_its_code_folder() -> None:
    src = (ROOT / "src/openjarvis/assistant/app/launcher.py").read_text("utf-8")
    assert '"root": str(Path(__file__).resolve().parents[4])' in src
    assert Path(updater.__file__).resolve().parents[4] == updater.root()

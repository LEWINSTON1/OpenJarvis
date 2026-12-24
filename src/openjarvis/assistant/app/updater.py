"""Stage 12: updates for an installed J.A.R.V.I.S.

The installer leaves ``install.json`` next to ``pyproject.toml``: which
GitHub repository and branch the copy came from and which commit it is.
``check()`` asks GitHub for the newest commit of that branch. ``apply()``
starts this file as a separate program (standard library only, copied to
a temporary folder) which waits for Jarvis to exit, downloads the new
source, swaps it in, runs ``uv sync`` and starts Jarvis again. If anything
fails, the old source is put back.

A git checkout (a developer copy) is never changed: it is only told how far
behind it is.
"""

from __future__ import annotations

import json
import os
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.request
import zipfile
from pathlib import Path
from typing import Any, Dict, List, Optional

INFO = "install.json"
# What an installed copy is made of (the same list the installer copies).
PARTS = [
    "src",
    "pyproject.toml",
    "uv.lock",
    "README.md",
    "LICENSE",
    "scripts/install",
    "deploy/windows",
    "configs/openjarvis/examples",
    "installer",
]
EXTRAS = ["desktop", "assistant"]
UA = {"User-Agent": "jarvis-updater", "Accept": "application/vnd.github+json"}


def root() -> Path:
    """The folder that holds pyproject.toml for the running code."""
    return Path(__file__).resolve().parents[4]


def info(base: Optional[Path] = None) -> Dict[str, Any]:
    base = base or root()
    data: Dict[str, Any] = {"dir": str(base), "kind": "unknown"}
    if (base / ".git").exists():
        data["kind"] = "git"
        try:
            data["commit"] = subprocess.run(
                ["git", "-C", str(base), "rev-parse", "HEAD"],
                capture_output=True, text=True, timeout=10, check=True,
            ).stdout.strip()  # fmt: skip
        except Exception:  # noqa: BLE001
            pass
    path = base / INFO
    if path.exists():
        try:
            data.update(json.loads(path.read_text(encoding="utf-8")))
            if data["kind"] != "git":
                data["kind"] = "installed"
        except (OSError, ValueError):
            pass
    return data


def _get_json(url: str, timeout: float = 15) -> Any:
    request = urllib.request.Request(url, headers=UA)
    with urllib.request.urlopen(request, timeout=timeout) as response:  # noqa: S310
        return json.loads(response.read().decode("utf-8"))


def latest(repo: str, branch: str, get=_get_json) -> Dict[str, str]:
    data = get(f"https://api.github.com/repos/{repo}/commits/{branch}")
    commit = data.get("commit", {})
    return {
        "commit": data["sha"],
        "date": (commit.get("committer") or {}).get("date", ""),
        "message": (commit.get("message") or "").splitlines()[0][:120],
    }


def check(base: Optional[Path] = None, get=_get_json) -> Dict[str, Any]:
    """What is installed, what is newest, and whether an update can be applied."""
    current = info(base)
    repo = current.get("repo", "LEWINSTON1/OpenJarvis")
    branch = current.get("branch", "")
    result: Dict[str, Any] = {"current": current, "can_apply": False}
    if not branch:
        result["message"] = (
            "Эта копия поставлена не установщиком: откуда брать обновления, неизвестно."
        )
        return result
    try:
        newest = latest(repo, branch, get)
    except Exception as exc:  # noqa: BLE001
        result["message"] = f"Не удалось связаться с GitHub: {exc}"
        return result
    result["latest"] = newest
    have = current.get("commit", "")
    if have and newest["commit"].startswith(have[:12]):
        result["message"] = "Установлена последняя версия."
        return result
    result["available"] = True
    if current["kind"] == "git":
        result["message"] = (
            "Есть новая версия. Это копия для разработки (git): обновите её через git."
        )
        return result
    result["can_apply"] = True
    result["message"] = f"Есть новая версия: {newest['message']}"
    return result


# -- applying (runs as a separate program) ------------------------------------


def start_apply(
    base: Optional[Path] = None, commit: str = "", wait_pid: Optional[int] = None
) -> None:
    """Hand the update to a copy of this file; the caller then quits Jarvis.

    *wait_pid* is the Jarvis to wait for (by default the calling process)."""
    base = base or root()
    pid = os.getpid() if wait_pid is None else wait_pid
    data = info(base)
    helper = Path(tempfile.mkdtemp(prefix="jarvis-update-")) / "jarvis_update.py"
    shutil.copy2(__file__, helper)
    python = Path(sys.executable)
    console = python.with_name("python.exe") if os.name == "nt" else python
    flags = 0
    if os.name == "nt":
        flags = subprocess.CREATE_NEW_CONSOLE  # the user sees the progress
    subprocess.Popen(  # noqa: S603 - our own helper
        [
            str(console), "-I", str(helper), "apply",
            "--dir", str(base), "--repo", data.get("repo", ""),
            "--commit", commit, "--wait-pid", str(pid),
        ],
        creationflags=flags, close_fds=True,
    )  # fmt: skip


def _say(text: str) -> None:
    print(text, flush=True)


def _wait_pid(pid: int, seconds: float = 60) -> None:
    if os.name != "nt":
        return
    import ctypes

    handle = ctypes.windll.kernel32.OpenProcess(0x00100000, False, pid)  # SYNCHRONIZE
    if handle:
        ctypes.windll.kernel32.WaitForSingleObject(handle, int(seconds * 1000))
        ctypes.windll.kernel32.CloseHandle(handle)


def _find_uv(data: Dict[str, Any]) -> str:
    for candidate in (
        data.get("uv", ""),
        shutil.which("uv") or "",
        str(Path.home() / ".local" / "bin" / ("uv.exe" if os.name == "nt" else "uv")),
    ):
        if candidate and Path(candidate).exists():
            return candidate
    raise RuntimeError("не нашёл uv")


def extract(archive: Path, target: Path, parts: List[str] = PARTS) -> None:
    """Unpack only the program's own parts from GitHub's zip into *target*."""
    with zipfile.ZipFile(archive) as z:
        names = z.namelist()
        top = names[0].split("/", 1)[0] + "/"
        for name in names:
            rel = name[len(top) :]
            if not rel or name.endswith("/"):
                continue
            if not any(rel == p or rel.startswith(p + "/") for p in parts):
                continue
            dest = (target / rel).resolve()
            if not str(dest).startswith(str(target.resolve())):
                continue  # never outside the folder
            dest.parent.mkdir(parents=True, exist_ok=True)
            with z.open(name) as src, open(dest, "wb") as out:
                shutil.copyfileobj(src, out)


def swap(base: Path, new: Path, old: Path, parts: List[str] = PARTS) -> None:
    old.mkdir(parents=True, exist_ok=True)
    for part in parts:
        if (base / part).exists():
            (old / part).parent.mkdir(parents=True, exist_ok=True)
            shutil.move(str(base / part), str(old / part))
        if (new / part).exists():
            (base / part).parent.mkdir(parents=True, exist_ok=True)
            shutil.move(str(new / part), str(base / part))


def apply(base: Path, repo: str, commit: str, wait_pid: int = 0) -> int:
    data = info(base)
    if data["kind"] != "installed":
        _say("Эта копия не из установщика — обновление не применяется.")
        return 1
    repo = repo or data["repo"]
    if wait_pid:
        _say("Жду, пока J.A.R.V.I.S. закроется…")
        _wait_pid(wait_pid)
        time.sleep(1)
    work = Path(tempfile.mkdtemp(prefix="jarvis-new-"))
    old = base / ".update-old"
    shutil.rmtree(old, ignore_errors=True)
    try:
        _say("Скачиваю новую версию с GitHub…")
        archive = work / "src.zip"
        url = f"https://codeload.github.com/{repo}/zip/{commit}"
        request = urllib.request.Request(url, headers={"User-Agent": "jarvis-updater"})
        with (
            urllib.request.urlopen(request, timeout=120) as r,
            open(archive, "wb") as f,
        ):  # noqa: S310
            shutil.copyfileobj(r, f)
        new = work / "new"
        extract(archive, new)
        if not (new / "pyproject.toml").exists():
            raise RuntimeError("в архиве нет программы")
        _say("Заменяю файлы программы (ваши данные не трогаются)…")
        swap(base, new, old)
        _say("Обновляю библиотеки (uv sync)…")
        env = dict(
            os.environ, SETUPTOOLS_SCM_PRETEND_VERSION=data.get("version", "1.0.0")
        )
        extras = [a for e in data.get("extras", EXTRAS) for a in ("--extra", e)]
        subprocess.run(  # noqa: S603
            [_find_uv(data), "sync", "--frozen", "--no-dev", *extras],
            cwd=base,
            env=env,
            check=True,
        )
    except Exception as exc:  # noqa: BLE001
        _say(f"Обновление не удалось: {exc}. Возвращаю прежнюю версию…")
        if old.exists():
            for part in PARTS:
                if (old / part).exists():
                    if (base / part).exists():
                        target = base / part
                        if target.is_dir():
                            shutil.rmtree(target)
                        else:
                            target.unlink()
                    shutil.move(str(old / part), str(base / part))
        _restart(base)
        return 1
    finally:
        shutil.rmtree(work, ignore_errors=True)
    shutil.rmtree(old, ignore_errors=True)
    data.update(commit=commit, updated_at=time.strftime("%Y-%m-%d %H:%M"))
    keep = {k: v for k, v in data.items() if k not in ("dir", "kind")}
    (base / INFO).write_text(json.dumps(keep, ensure_ascii=False, indent=2), "utf-8")
    _say("Готово. Запускаю J.A.R.V.I.S.")
    _restart(base)
    return 0


def _restart(base: Path) -> None:
    pythonw = base / ".venv" / "Scripts" / "pythonw.exe"
    if pythonw.exists():
        subprocess.Popen(  # noqa: S603
            [str(pythonw), "-m", "openjarvis.assistant.app.launcher"],
            cwd=base, close_fds=True,
        )  # fmt: skip


def runs_from(running: Dict[str, Any], base: Path) -> bool:
    """Whether the running Jarvis described by app.json is the copy in *base*.

    On Windows a venv's pythonw.exe starts the shared Python, so the process's
    own program is not in *base*; the app records its code folder instead."""
    base = base.resolve()
    if running.get("root"):
        return Path(running["root"]).resolve() == base
    try:  # older versions: look at the process and the one that started it
        import psutil

        proc = psutil.Process(int(running["pid"]))
        chain = [proc] + proc.parents()[:1]
        return any(Path(p.exe()).resolve().is_relative_to(base) for p in chain)
    except Exception:  # noqa: BLE001
        return False


def stop_if_ours(base: Path) -> bool:
    """Quit the running Jarvis only if it runs from *base* (the uninstaller and
    the installer use this: another copy of Jarvis is left alone)."""
    from openjarvis.assistant.app import launcher

    running = launcher.running_instance()
    if running is None or not runs_from(running, base):
        return False
    return launcher.stop_instance()


def main(argv: Optional[List[str]] = None) -> int:
    import argparse

    parser = argparse.ArgumentParser()
    parser.add_argument("command", choices=["apply", "stop-if-ours"])
    parser.add_argument("--dir", required=True)
    parser.add_argument("--repo", default="")
    parser.add_argument("--commit", default="")
    parser.add_argument("--wait-pid", type=int, default=0)
    args = parser.parse_args(argv)
    if args.command == "stop-if-ours":
        print("stopped" if stop_if_ours(Path(args.dir)) else "not running here")
        return 0
    code = apply(Path(args.dir), args.repo, args.commit, args.wait_pid)
    if os.name == "nt":
        input("\nНажмите Enter, чтобы закрыть это окно.")
    return code


if __name__ == "__main__":
    sys.exit(main())

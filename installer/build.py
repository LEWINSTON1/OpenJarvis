"""Build the J.A.R.V.I.S. Windows installer.

    uv run python installer/build.py            # from the committed HEAD
    uv run python installer/build.py --ref <commit> --version 1.0.1

Takes the program files from a git commit (never uncommitted edits), writes
``install.json`` (where updates come from), and compiles ``jarvis.iss`` with
Inno Setup (ISCC.exe). The result is ``installer/Output/JARVIS-Setup-<v>.exe``.
"""

from __future__ import annotations

import argparse
import io
import json
import os
import shutil
import subprocess
import sys
import time
import zipfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
sys.path.insert(0, str(ROOT / "src"))

from openjarvis.assistant.app.updater import EXTRAS, PARTS  # noqa: E402

REPO = "LEWINSTON1/OpenJarvis"
BRANCH = "claude/ecstatic-fermi-t0hane"


def git(*args: str) -> bytes:
    return subprocess.run(
        ["git", "-C", str(ROOT), *args], capture_output=True, check=True
    ).stdout


def payload(ref: str, version: str, out: Path) -> dict:
    """Unpack the program's parts at *ref* into *out*; returns install.json."""
    commit = git("rev-parse", ref).decode().strip()
    archive = git("archive", "--format=zip", commit, *PARTS)
    if out.exists():
        shutil.rmtree(out)
    out.mkdir(parents=True)
    with zipfile.ZipFile(io.BytesIO(archive)) as z:
        z.extractall(out)
    info = {
        "repo": REPO,
        "branch": BRANCH,
        "commit": commit,
        "version": version,
        "built": time.strftime("%Y-%m-%d %H:%M"),
        "extras": list(EXTRAS),
    }
    (out / "install.json").write_text(json.dumps(info, indent=2), encoding="utf-8")
    return info


def find_iscc() -> Path:
    for base in (
        os.environ.get("LOCALAPPDATA", ""),
        os.environ.get("ProgramFiles(x86)", ""),
        os.environ.get("ProgramFiles", ""),
    ):
        for sub in ("Programs/Inno Setup 6", "Inno Setup 6"):
            exe = Path(base) / sub / "ISCC.exe"
            if base and exe.exists():
                return exe
    found = shutil.which("ISCC")
    if found:
        return Path(found)
    raise SystemExit(
        "Inno Setup не найден: winget install -e --id JRSoftware.InnoSetup"
    )


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--ref", default="HEAD")
    parser.add_argument("--version", default="1.0.0")
    parser.add_argument("--payload-only", action="store_true")
    args = parser.parse_args()
    out = HERE / "build" / "payload"
    info = payload(args.ref, args.version, out)
    print(f"Файлы программы: коммит {info['commit'][:12]}, {out}")
    if args.payload_only:
        return 0
    subprocess.run(
        [str(find_iscc()), f"/DAppVersion={args.version}", str(HERE / "jarvis.iss")],
        check=True,
    )
    print(f"Готово: {HERE / 'Output' / f'JARVIS-Setup-{args.version}.exe'}")
    return 0


if __name__ == "__main__":
    sys.exit(main())

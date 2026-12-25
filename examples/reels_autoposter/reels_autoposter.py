#!/usr/bin/env python3
"""Prepare vertical clips and publish them as Instagram Reels from a queue.

Uses only the standard library, plus ffmpeg/ffprobe for ``prepare``.
See README.md for the folder layout and the Instagram account setup.
"""

from __future__ import annotations

import argparse
import contextlib
import json
import os
import subprocess
import sys
import tempfile
import textwrap
import time
import urllib.error
import urllib.request
from datetime import datetime, timezone
from pathlib import Path
from urllib.parse import urlencode

GRAPH = "https://graph.facebook.com"
VIDEO_EXTENSIONS = {".mp4", ".mov", ".mkv", ".webm"}
COVER_SECONDS = 0.5
MAX_CAPTION = 2200
MAX_SECONDS = 15 * 60


class ReelsError(RuntimeError):
    """An expected failure with a message meant for the operator."""


# --- prepare ---------------------------------------------------------------


def probe(path: Path) -> tuple[float, bool]:
    """Return (duration in seconds, has audio)."""
    out = subprocess.run(
        ["ffprobe", "-v", "error", "-show_entries"]
        + ["format=duration:stream=codec_type", "-of", "json", str(path)],
        check=True,
        capture_output=True,
        text=True,
    ).stdout
    data = json.loads(out)
    kinds = [s.get("codec_type") for s in data.get("streams", [])]
    if "video" not in kinds:
        raise ReelsError(f"{path.name}: no video stream")
    return float(data["format"]["duration"]), "audio" in kinds


def read_text(path: Path) -> tuple[str, str]:
    """Split a sidecar file: first line is the hook, the rest is the caption."""
    if not path.exists():
        raise ReelsError(f"missing {path.name} (line 1: hook, then the caption)")
    hook, _, caption = path.read_text(encoding="utf-8-sig").partition("\n")
    caption = caption.strip()
    if len(caption) > MAX_CAPTION:
        raise ReelsError(f"{path.name}: caption is over {MAX_CAPTION} characters")
    if caption.count("#") > 30:
        raise ReelsError(f"{path.name}: more than 30 hashtags")
    return hook.strip(), caption


def build_command(
    video: Path,
    output: Path,
    duration: float,
    has_audio: bool,
    hook_file: str | None,
    font: str | None,
    cover: Path | None,
) -> list[str]:
    """Fit any video into 1080x1920 over a blurred copy of itself."""
    cmd = ["ffmpeg", "-y", "-v", "error", "-i", str(video)]
    if has_audio:
        audio = "0:a:0"
    else:
        cmd += ["-f", "lavfi", "-i", "anullsrc=r=48000:cl=stereo"]
        audio = "1:a:0"
    fill = "scale=1080:1920:force_original_aspect_ratio=increase,crop=1080:1920"
    graph = (
        f"[0:v:0]split[a][b];[a]{fill},boxblur=30:2[bg];"
        "[b]scale=1080:1920:force_original_aspect_ratio=decrease[fg];"
        "[bg][fg]overlay=(W-w)/2:(H-h)/2,fps=30,setsar=1"
    )
    if hook_file:
        # Relative name: the command runs inside the folder that holds it.
        graph += (
            f",drawtext=fontfile=font:textfile={hook_file}:expansion=none"
            ":fontsize=64:fontcolor=white:borderw=6:bordercolor=black"
            ":line_spacing=12:x=(w-text_w)/2:y=260:enable='lt(t,3)'"
        )
    total = duration
    if cover:
        cmd += ["-loop", "1", "-t", str(COVER_SECONDS), "-i", str(cover)]
        index = 1 if has_audio else 2
        total += COVER_SECONDS
        graph += (
            f",format=yuv420p[main];[{index}:v]{fill},fps=30,setsar=1,"
            "format=yuv420p[cover];[main][cover]concat=n=2:v=1:a=0[v]"
        )
    else:
        graph += ",format=yuv420p[v]"
    graph += f";[{audio}]apad[aud]"
    cmd += ["-filter_complex", graph, "-map", "[v]", "-map", "[aud]"]
    cmd += ["-t", f"{total:.3f}", "-c:v", "libx264", "-preset", "veryfast"]
    cmd += ["-crf", "21", "-c:a", "aac", "-b:a", "128k", "-ar", "48000"]
    return cmd + ["-movflags", "+faststart", str(output)]


def prepare(root: Path, font: str | None) -> int:
    """Render every clip in inbox/ that is not in queue/ yet."""
    inbox, queue = root / "inbox", root / "queue"
    inbox.mkdir(parents=True, exist_ok=True)
    queue.mkdir(exist_ok=True)
    cover = next(
        (p for p in (root / "cover.jpg", root / "cover.png") if p.exists()), None
    )
    failed = 0
    seen: set[str] = set()
    for video in sorted(inbox.iterdir()):
        if video.suffix.lower() not in VIDEO_EXTENSIONS:
            continue
        meta = queue / f"{video.stem}.json"
        try:
            if video.stem in seen:
                raise ReelsError(f"{video.name}: another clip has the same name")
            seen.add(video.stem)
            if meta.exists():
                continue
            hook, caption = read_text(video.with_suffix(".txt"))
            duration, has_audio = probe(video)
            if not 3 <= duration <= MAX_SECONDS - COVER_SECONDS:
                raise ReelsError(f"{video.name}: must last from 3 s to 15 min")
            if hook and not font:
                raise ReelsError("a hook needs a font: pass --font /path/to/font.ttf")
            output = queue / f"{video.stem}.mp4"
            with tempfile.TemporaryDirectory() as tmp:
                if hook:
                    Path(tmp, "font").symlink_to(Path(font).resolve(strict=True))
                    lines = "\n".join(textwrap.wrap(hook, 26))
                    Path(tmp, "hook.txt").write_text(lines, encoding="utf-8")
                cmd = build_command(
                    video.resolve(),
                    output.resolve(),
                    duration,
                    has_audio,
                    "hook.txt" if hook else None,
                    font,
                    cover.resolve() if cover else None,
                )
                subprocess.run(cmd, check=True, cwd=tmp, capture_output=True, text=True)
            offset = int((duration + COVER_SECONDS / 2) * 1000) if cover else 0
            save(meta, {"status": "ready", "caption": caption, "thumb_offset": offset})
            print(f"ready: {output.name}")
        except (ReelsError, OSError, subprocess.CalledProcessError) as exc:
            failed += 1
            detail = getattr(exc, "stderr", None) or exc
            print(f"failed: {video.name}: {detail}", file=sys.stderr)
    return 1 if failed else 0


# --- publish ---------------------------------------------------------------


def save(path: Path, data: dict) -> None:
    """Write atomically, so a crash cannot leave a half-written state."""
    tmp = path.with_suffix(".tmp")
    tmp.write_text(json.dumps(data, ensure_ascii=False, indent=2), encoding="utf-8")
    os.replace(tmp, path)


def request(url: str, headers: dict, data=None, timeout: int = 60) -> dict:
    """Send one request and return its JSON. Never puts the token in an error."""
    method = "GET" if data is None else "POST"
    req = urllib.request.Request(url, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(req, timeout=timeout) as response:
            return json.load(response)
    except urllib.error.HTTPError as exc:
        body = exc.read().decode("utf-8", "replace")[:500]
        raise ReelsError(f"Instagram answered HTTP {exc.code}: {body}") from exc
    except (OSError, ValueError) as exc:
        raise ReelsError(f"request failed: {exc}") from exc


class Instagram:
    def __init__(self, account: str, token: str, version: str) -> None:
        self.account, self.token = account, token
        self.base = f"{GRAPH}/{version}"

    def call(self, path: str, query: dict | None = None, form: dict | None = None):
        url = f"{self.base}/{path}" + (f"?{urlencode(query)}" if query else "")
        data = urlencode(form).encode() if form is not None else None
        return request(url, {"Authorization": f"Bearer {self.token}"}, data)

    def quota_left(self) -> int:
        reply = self.call(
            f"{self.account}/content_publishing_limit",
            {"fields": "config,quota_usage"},
        )
        row = reply["data"][0]
        return row["config"]["quota_total"] - row["quota_usage"]

    def upload(self, video: Path, caption: str, thumb_offset: int) -> str:
        form = {"media_type": "REELS", "upload_type": "resumable"}
        form |= {"caption": caption, "thumb_offset": thumb_offset}
        reply = self.call(f"{self.account}/media", form=form)
        uri = reply["uri"]
        if not uri.startswith("https://rupload.facebook.com/"):
            raise ReelsError("unexpected upload address; the token was not sent")
        size = str(video.stat().st_size)
        headers = {"Authorization": f"OAuth {self.token}", "offset": "0"}
        headers |= {"file_size": size, "Content-Length": size}
        headers["Content-Type"] = "application/octet-stream"
        with video.open("rb") as stream:
            request(uri, headers, stream, timeout=600)
        return reply["id"]

    def wait(self, container: str, attempts: int = 60, pause: float = 5) -> None:
        for _ in range(attempts):
            status = self.call(container, {"fields": "status_code"})["status_code"]
            if status == "FINISHED":
                return
            if status != "IN_PROGRESS":
                raise ReelsError(f"Instagram could not process the video: {status}")
            time.sleep(pause)
        raise ReelsError("Instagram is still processing the video; try again later")

    def publish(self, container: str) -> str:
        form = {"creation_id": container}
        return self.call(f"{self.account}/media_publish", form=form)["id"]


@contextlib.contextmanager
def lock(root: Path):
    """Stop two scheduled runs from publishing the same clip."""
    path = root / "publish.lock"
    try:
        os.close(os.open(path, os.O_CREAT | os.O_EXCL))
    except FileExistsError:
        raise ReelsError(
            f"{path} exists: another run is active, or one crashed. "
            "Delete it once no run is active."
        ) from None
    try:
        yield
    finally:
        path.unlink(missing_ok=True)


def publish_next(root: Path, make_client, dry_run: bool = False) -> int:
    """Publish the first ready clip, by file name."""
    items = [
        (path, json.loads(path.read_text(encoding="utf-8")))
        for path in sorted((root / "queue").glob("*.json"))
    ]
    stuck = [path.stem for path, item in items if item["status"] == "publishing"]
    if stuck:
        print(
            f"check on Instagram whether these went out: {', '.join(stuck)}. "
            'Then set "status" to "published" or "ready" in their .json.',
            file=sys.stderr,
        )
    ready = [(path, item) for path, item in items if item["status"] == "ready"]
    if not ready:
        print("queue is empty")
        return 1 if stuck else 0
    path, item = ready[0]
    video = path.with_suffix(".mp4")
    if dry_run:
        print(f"next: {video.name}\n{item['caption']}\nleft in queue: {len(ready)}")
        return 0
    client = make_client()
    if client.quota_left() < 1:
        raise ReelsError("the 24-hour publishing limit of this account is used up")
    container = client.upload(video, item["caption"], item["thumb_offset"])
    client.wait(container)
    # From here a failure is ambiguous, so the clip is never retried by itself.
    save(path, item | {"status": "publishing", "container": container})
    media_id = client.publish(container)
    now = datetime.now(timezone.utc).isoformat(timespec="seconds")
    done = {"status": "published", "media_id": media_id, "published_at": now}
    save(path, item | done)
    print(f"published: {video.name} (id {media_id}), left: {len(ready) - 1}")
    return 0


def client_from_env() -> Instagram:
    names = ("IG_USER_ID", "IG_ACCESS_TOKEN", "IG_API_VERSION")
    missing = [name for name in names if not os.environ.get(name)]
    if missing:
        raise ReelsError(f"set {', '.join(missing)} first (see README.md)")
    return Instagram(*(os.environ[name] for name in names))


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=Path("reels"))
    commands = parser.add_subparsers(dest="command", required=True)
    prep = commands.add_parser("prepare", help="render inbox/ into queue/")
    prep.add_argument("--font", help="TTF/OTF font for the on-screen hook")
    pub = commands.add_parser("publish", help="publish the next clip")
    pub.add_argument("--dry-run", action="store_true", help="only show the next clip")
    args = parser.parse_args(argv)
    try:
        if args.command == "prepare":
            return prepare(args.root, args.font)
        if args.dry_run:
            return publish_next(args.root, client_from_env, dry_run=True)
        args.root.mkdir(parents=True, exist_ok=True)
        with lock(args.root):
            return publish_next(args.root, client_from_env)
    except ReelsError as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())

"""Stage 8: documents — read PDF, Word, Excel and text files; search inside
them; create new ones.

Only on request: a document is read when the user names it («перескажи
документ отчёт»), and the search inside files looks only through the usual
personal folders, with size and time limits. Nothing is read in the
background and nothing leaves the computer (summaries use the local model).
"""

from __future__ import annotations

import logging
import re
import time
import zipfile
from dataclasses import dataclass
from pathlib import Path
from typing import Iterable, List, Optional

logger = logging.getLogger(__name__)

TEXT_EXT = {".txt", ".md", ".csv", ".log", ".json", ".ini", ".xml", ".rtf"}
HTML_EXT = {".html", ".htm"}
DOC_EXT = {".docx", ".pdf", ".xlsx", ".xlsm", ".pptx"} | TEXT_EXT | HTML_EXT
# Pictures are read with Windows's OCR, only when asked (never while searching).
IMAGE_EXT = {".png", ".jpg", ".jpeg", ".bmp", ".tif", ".tiff", ".gif"}
READABLE_EXT = DOC_EXT | IMAGE_EXT
SCAN_NOTE = "[Текст распознан"
MAX_BYTES = 30 << 20  # bigger files are not opened
MAX_CHARS = 300_000
PDF_PAGES = 80
SHEET_ROWS = 400


class UnsupportedDocument(Exception):
    pass


def read_document(path: Path, limit: int = MAX_CHARS, quick: bool = False) -> str:
    """The text of *path*; ``UnsupportedDocument`` when it is not one we read.
    *quick* (for searching): only the first PDF pages and table rows."""
    ext = path.suffix.lower()
    if ext not in READABLE_EXT or (quick and ext in IMAGE_EXT):
        raise UnsupportedDocument(f"«{path.suffix or path.name}» я не читаю")
    if path.stat().st_size > MAX_BYTES:
        raise UnsupportedDocument("файл больше 30 МБ")
    if ext in IMAGE_EXT:
        text = _image(path)
    elif ext == ".docx":
        text = _docx(path)
    elif ext == ".pdf":
        text = _pdf(path, 15 if quick else PDF_PAGES, scans=not quick)
    elif ext in (".xlsx", ".xlsm"):
        text = _xlsx(path, 150 if quick else SHEET_ROWS)
    elif ext == ".pptx":
        text = _pptx(path)
    elif ext in HTML_EXT:
        text = html_to_text(_decode(path.read_bytes()))
    else:
        text = _decode(path.read_bytes())
        if ext == ".rtf":
            text = _rtf(text)
    return _tidy(text)[:limit]


def _decode(data: bytes) -> str:
    for enc in ("utf-8-sig", "cp1251"):
        try:
            return data.decode(enc)
        except UnicodeDecodeError:
            continue
    return data.decode("utf-8", "replace")


def _tidy(text: str) -> str:
    text = text.replace("\r", "")
    text = re.sub(r"[ \t\u00a0]+", " ", text)
    text = re.sub(r"\n\s*\n+", "\n\n", text)
    return text.strip()


def _docx(path: Path) -> str:
    try:
        import docx
    except ImportError as exc:
        raise UnsupportedDocument("нет библиотеки python-docx") from exc
    d = docx.Document(str(path))
    parts = [p.text for p in d.paragraphs if p.text.strip()]
    for table in d.tables:
        for row in table.rows:
            cells = [c.text.strip() for c in row.cells]
            if any(cells):
                parts.append(" | ".join(cells))
    return "\n".join(parts)


def _image(path: Path) -> str:
    from openjarvis.assistant import ocr

    try:
        text = ocr.read_image(path)
    except ocr.OcrUnavailable as exc:
        raise UnsupportedDocument(str(exc)) from exc
    except (OSError, ValueError) as exc:  # not a picture Windows can open
        raise UnsupportedDocument("картинку не удалось открыть") from exc
    if not text.strip():
        raise UnsupportedDocument("на картинке не нашёл текста")
    return f"{SCAN_NOTE} с картинки]\n{text}"


def _pdf(path: Path, max_pages: int = PDF_PAGES, scans: bool = False) -> str:
    try:
        from pypdf import PdfReader
    except ImportError as exc:
        raise UnsupportedDocument("нет библиотеки pypdf") from exc
    reader = PdfReader(str(path))
    if reader.is_encrypted:
        try:
            reader.decrypt("")
        except Exception as exc:  # noqa: BLE001
            raise UnsupportedDocument("PDF защищён паролем") from exc
    pages = []
    for page in reader.pages[:max_pages]:
        try:
            pages.append(page.extract_text() or "")
        except Exception:  # noqa: BLE001
            continue
    text = "\n\n".join(pages)
    if text.strip():
        return text
    if not scans:
        raise UnsupportedDocument("в этом PDF нет текста — похоже, это скан (картинки)")
    from openjarvis.assistant import ocr

    try:
        text, read, total = ocr.read_scanned_pdf(path)
    except ocr.OcrUnavailable as exc:
        raise UnsupportedDocument(f"это скан, а {exc}") from exc
    if not text.strip():
        raise UnsupportedDocument("это скан, но текста на страницах не нашёл")
    part = f": {read} из {total} страниц" if read < total else ""
    return f"{SCAN_NOTE} со скана{part}]\n{text}"


def _xlsx(path: Path, rows: int = SHEET_ROWS) -> str:
    try:
        import openpyxl
    except ImportError as exc:
        raise UnsupportedDocument("нет библиотеки openpyxl") from exc
    wb = openpyxl.load_workbook(str(path), read_only=True, data_only=True)
    parts = []
    try:
        for ws in wb.worksheets:
            parts.append(f"Лист «{ws.title}»:")
            for i, row in enumerate(ws.iter_rows(values_only=True)):
                if i >= rows:
                    parts.append("…")
                    break
                cells = ["" if v is None else str(v) for v in row]
                if any(cells):
                    parts.append(" | ".join(cells).rstrip(" |"))
    finally:
        wb.close()
    return "\n".join(parts)


def _pptx(path: Path) -> str:
    # The slides are XML inside the zip; no extra library needed.
    parts = []
    with zipfile.ZipFile(path) as z:
        names = sorted(
            (n for n in z.namelist() if re.match(r"ppt/slides/slide\d+\.xml$", n)),
            key=lambda n: int(re.findall(r"\d+", n)[-1]),
        )
        for i, name in enumerate(names, 1):
            xml = z.read(name).decode("utf-8", "replace")
            words = re.findall(r"<a:t>([^<]*)</a:t>", xml)
            if words:
                parts.append(f"Слайд {i}: " + " ".join(words))
    return "\n".join(parts)


def _rtf(text: str) -> str:
    text = re.sub(
        r"\\'([0-9a-f]{2})",
        lambda m: bytes([int(m.group(1), 16)]).decode("cp1251", "replace"),
        text,
    )  # noqa: E501
    text = re.sub(r"\\[a-z]+-?\d* ?|[{}]", "", text)
    return text


def html_to_text(html: str) -> str:
    """The readable text of a page: no scripts, menus or footers."""
    try:
        import lxml.html
    except ImportError:
        return re.sub(r"<[^>]+>", " ", html)
    try:
        doc = lxml.html.fromstring(html)
    except Exception:  # noqa: BLE001
        return ""
    for bad in doc.xpath("//script|//style|//noscript|//svg|//template"):
        bad.drop_tree()

    def size(el) -> int:
        return len(" ".join(el.text_content().split()))

    total = size(doc) or 1
    # Menus and footers go, unless a site wraps the whole page in one.
    for bad in doc.xpath("//nav|//footer|//header|//aside"):
        if bad.getparent() is not None and size(bad) < total * 0.4:
            bad.drop_tree()
    candidates = doc.xpath("//article|//main|//*[@role='main']")
    best = max(candidates, key=size) if candidates else None
    root = best if best is not None and size(best) >= 500 else doc
    blocks = []
    for el in root.iter("h1", "h2", "h3", "h4", "p", "li", "td", "th", "dd", "dt",
                        "pre", "blockquote"):  # fmt: skip
        t = " ".join(el.text_content().split())
        if len(t) > 1:
            blocks.append(t)
    if sum(len(b) for b in blocks) < 500:
        # Text laid out in plain <div>s: take the lines as they are.
        lines = (" ".join(x.split()) for x in root.itertext())
        blocks = [x for x in lines if len(x) > 1]
    # Drop repeated lines (menus, cards).
    seen, out = set(), []
    for b in blocks:
        if b not in seen:
            seen.add(b)
            out.append(b)
    return "\n".join(out)


# -- search inside files --------------------------------------------------------------


@dataclass
class Hit:
    path: Path
    snippet: str


def _norm(text: str) -> str:
    return text.lower().replace("ё", "е")


def search_inside(
    query: str,
    roots: Iterable[Path],
    *,
    limit: int = 10,
    seconds: float = 25.0,
    max_files: int = 3000,
    max_depth: int = 5,
    reader=None,
    clock=time.monotonic,
) -> tuple:
    """Documents whose text contains every word of *query*.

    Returns ``(hits, complete)``: *complete* is False when the time or file
    budget ran out before every folder was looked through."""
    words = [w for w in _norm(query).split() if len(w) > 1]
    if not words:
        return [], True
    read = reader or _cached_quick_read
    deadline = clock() + seconds
    hits: List[Hit] = []
    looked = 0
    complete = True
    for root in roots:
        if not root.is_dir():
            continue
        stack = [(root, 0)]
        while stack:
            folder, depth = stack.pop()
            try:
                entries = list(folder.iterdir())
            except OSError:
                continue
            for entry in entries:
                if clock() > deadline or looked >= max_files:
                    return hits, False
                name = entry.name
                if name.startswith((".", "$", "~$")):
                    continue
                try:
                    if entry.is_dir():
                        if depth < max_depth and name.lower() not in _SKIP_DIRS:
                            stack.append((entry, depth + 1))
                        continue
                    if entry.suffix.lower() not in DOC_EXT:
                        continue
                    if entry.stat().st_size > SEARCH_BYTES:
                        continue
                    looked += 1
                    text = read(entry, 200_000)
                except (OSError, UnsupportedDocument, zipfile.BadZipFile):
                    continue
                except Exception:  # noqa: BLE001 - a broken file
                    logger.debug("Reading %s failed", entry, exc_info=True)
                    continue
                low = _norm(text)
                if all(w in low for w in words):
                    hits.append(Hit(entry, _snippet(text, low, words[0])))
                    if len(hits) >= limit:
                        return hits, complete
    return hits, complete


SEARCH_BYTES = 10 << 20  # the search skips bigger files
# Text already read in this session, by (path, size, mtime): a second search
# is fast. Only in memory; nothing is written to disk.
_CACHE: dict = {}
_CACHE_MAX = 3000


def _cached_quick_read(path: Path, limit: int) -> str:
    st = path.stat()
    key = (str(path), st.st_size, st.st_mtime)
    text = _CACHE.get(key)
    if text is None:
        text = read_document(path, limit, quick=True)
        if len(_CACHE) >= _CACHE_MAX:
            _CACHE.pop(next(iter(_CACHE)))
        _CACHE[key] = text
    return text


_SKIP_DIRS = {"node_modules", "appdata", "venv", ".venv", "__pycache__", "steamapps"}


def _snippet(text: str, low: str, word: str, width: int = 90) -> str:
    i = low.find(word)
    start = max(0, i - width // 2)
    piece = " ".join(text[start : start + width].split())
    return ("…" if start else "") + piece + "…"


# -- create ---------------------------------------------------------------------------


_BAD_NAME = re.compile(r'[<>:"/\\|?*\x00-\x1f]')


def safe_name(name: str) -> str:
    name = _BAD_NAME.sub("", name).strip(" .")
    return name[:80] or "Документ"


def unique_path(folder: Path, name: str, ext: str) -> Path:
    path = folder / f"{name}{ext}"
    n = 2
    while path.exists():
        path = folder / f"{name} ({n}){ext}"
        n += 1
    return path


def create_docx(path: Path, title: str, text: str = "") -> Path:
    import docx

    d = docx.Document()
    d.add_heading(title, level=1)
    for para in [p for p in text.split("\n") if p.strip()]:
        d.add_paragraph(para.strip())
    d.save(str(path))
    return path


def create_xlsx(path: Path, title: str, columns: Optional[List[str]] = None) -> Path:
    import openpyxl
    from openpyxl.styles import Font

    wb = openpyxl.Workbook()
    ws = wb.active
    ws.title = safe_name(title)[:31]
    if columns:
        ws.append(columns)
        for cell in ws[1]:
            cell.font = Font(bold=True)
    wb.save(str(path))
    return path


__all__ = [
    "DOC_EXT",
    "Hit",
    "UnsupportedDocument",
    "create_docx",
    "create_xlsx",
    "html_to_text",
    "read_document",
    "safe_name",
    "search_inside",
    "unique_path",
]

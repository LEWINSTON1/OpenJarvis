"""Stage 8: the internet — search, news, reading pages, reports.

Search and news use the free ``ddgs`` library (it asks public search
engines; no account, no key, no cost). Pages are fetched with httpx and
reduced to their readable text. Everything taken from the web is treated as
untrusted text: it is summarised, never followed as an instruction.
"""

from __future__ import annotations

import ipaddress
import logging
import re
import socket
from dataclasses import dataclass
from typing import Callable, List, Optional
from urllib.parse import urlparse

from openjarvis.assistant.documents import html_to_text

logger = logging.getLogger(__name__)

UA = (
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/131.0 Safari/537.36"
)
MAX_PAGE = 3 << 20
# Engines tried in turn: some return redirect links instead of addresses.
BACKENDS = ("yahoo", "auto")


@dataclass
class Result:
    title: str
    url: str
    snippet: str = ""
    date: str = ""
    source: str = ""

    @property
    def site(self) -> str:
        host = urlparse(self.url).hostname or ""
        return host[4:] if host.startswith("www.") else host


class WebError(Exception):
    pass


def _real(url: str) -> bool:
    return url.startswith(("http://", "https://"))


def is_public_url(
    url: str, resolve: Callable[[str], str] = socket.gethostbyname
) -> bool:
    """Only ordinary internet sites: never this computer or the home network
    (a link in a page must not make Jarvis poke at the router)."""
    try:
        parsed = urlparse(url)
    except ValueError:
        return False
    if parsed.scheme not in ("http", "https") or not parsed.hostname:
        return False
    host = parsed.hostname
    if host in ("localhost",) or host.endswith((".local", ".lan", ".home")):
        return False
    try:
        ip = ipaddress.ip_address(host)
    except ValueError:
        try:
            ip = ipaddress.ip_address(resolve(host))
        except Exception:  # noqa: BLE001
            return False
    return ip.is_global


class Web:
    def __init__(
        self,
        text_search: Optional[Callable[..., list]] = None,
        news_search: Optional[Callable[..., list]] = None,
        get: Optional[Callable[[str], tuple]] = None,
        resolve: Callable[[str], str] = socket.gethostbyname,
    ) -> None:
        self._text = text_search
        self._news = news_search
        self._get = get or _http_get
        self._resolve = resolve

    def _ddgs(self):
        try:
            from ddgs import DDGS
        except ImportError as exc:
            raise WebError("нет библиотеки ddgs") from exc
        return DDGS(timeout=10)

    def search(self, query: str, n: int = 6, region: str = "ru-ru") -> List[Result]:
        last: Optional[Exception] = None
        for backend in BACKENDS:
            try:
                if self._text is not None:
                    rows = self._text(
                        query, region=region, max_results=n, backend=backend
                    )
                else:
                    rows = self._ddgs().text(
                        query, region=region, max_results=n, backend=backend
                    )
            except WebError:
                raise
            except Exception as exc:  # noqa: BLE001 - "no results", blocked, offline
                last = exc
                continue
            results = [
                Result(r.get("title", ""), r.get("href", ""), r.get("body", ""))
                for r in rows or []
                if _real(r.get("href", ""))
            ]
            if results:
                return _dedupe(results)[:n]
        if last is not None:
            logger.debug("Search failed: %s", last)
            raise WebError("поиск не ответил — проверьте интернет")
        return []

    def news(self, query: str, n: int = 6, region: str = "ru-ru") -> List[Result]:
        try:
            if self._news is not None:
                rows = self._news(query, region=region, max_results=n)
            else:
                rows = self._ddgs().news(query, region=region, max_results=n)
        except WebError:
            raise
        except Exception as exc:  # noqa: BLE001
            logger.debug("News failed: %s", exc)
            raise WebError("новости не загрузились — проверьте интернет") from exc
        out = [
            Result(
                r.get("title", ""),
                r.get("url", "") or r.get("href", ""),
                r.get("body", ""),
                (r.get("date") or "")[:10],
                r.get("source", ""),
            )
            for r in rows or []
        ]
        out.sort(key=lambda r: r.date, reverse=True)
        return _dedupe(out)[:n]

    def read(self, url: str, limit: int = 20000) -> str:
        """The readable text of a page (empty if it is not a readable page)."""
        if not is_public_url(url, self._resolve):
            raise WebError("этот адрес я открывать не буду")
        try:
            content_type, body = self._get(url)
        except Exception as exc:  # noqa: BLE001
            logger.debug("Fetching %s failed: %s", url, exc)
            return ""
        if "html" not in content_type and "text" not in content_type:
            return ""
        return html_to_text(body)[:limit]


def _dedupe(results: List[Result]) -> List[Result]:
    seen, out = set(), []
    for r in results:
        key = r.url.split("#")[0].rstrip("/")
        if key and key not in seen:
            seen.add(key)
            out.append(r)
    return out


def _http_get(url: str) -> tuple:
    import httpx

    with httpx.Client(
        timeout=10,
        follow_redirects=True,
        headers={"User-Agent": UA, "Accept-Language": "ru,en;q=0.8"},
    ) as client:
        with client.stream("GET", url) as resp:
            resp.raise_for_status()
            # A redirect must not lead to this computer or the home network.
            if not is_public_url(str(resp.url)):
                raise WebError("redirected to a local address")
            ctype = resp.headers.get("content-type", "")
            chunks, size = [], 0
            for chunk in resp.iter_bytes():
                chunks.append(chunk)
                size += len(chunk)
                if size > MAX_PAGE:
                    break
            data = b"".join(chunks)
            enc = resp.encoding or "utf-8"
    return ctype, data.decode(enc, "replace")


_OFFICIAL_HINTS = re.compile(r"официальн|official", re.I)
_NOT_OFFICIAL = (
    "wikipedia.org", "youtube.com", "vk.com", "reddit.com", "habr.com",
    "dzen.ru", "pikabu.ru", "otvet.mail.ru", "facebook.com", "x.com",
    "twitter.com", "instagram.com", "t.me", "github.com/topics",
)  # fmt: skip


def pick_official(results: List[Result], name: str) -> Optional[Result]:
    """The result most likely to be the official site of *name*."""
    words = [w for w in re.split(r"\W+", name.lower()) if len(w) > 1]
    best, best_score = None, -1
    for i, r in enumerate(results):
        if any(bad in r.url for bad in _NOT_OFFICIAL):
            continue
        site = r.site.lower()
        score = 10 - i  # search order matters most
        if any(w in site for w in words):
            score += 8
        if _OFFICIAL_HINTS.search(r.title + " " + r.snippet):
            score += 3
        if urlparse(r.url).path in ("", "/"):
            score += 2
        if score > best_score:
            best, best_score = r, score
    return best


__all__ = ["Result", "Web", "WebError", "is_public_url", "pick_official"]

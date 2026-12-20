"""Find the first YouTube video for a query, so "включи на ютубе X" plays it.

YouTube's search page embeds its results as JSON with ``"videoId"`` keys; the
first one is the top result. No API key is needed. If the page cannot be
fetched or parsed, callers fall back to opening the search page itself.
"""

from __future__ import annotations

import logging
import re
import urllib.parse
import urllib.request
from typing import Callable, Optional

logger = logging.getLogger(__name__)

_VIDEO_ID = re.compile(r'"videoId"\s*:\s*"([A-Za-z0-9_-]{11})"')
_USER_AGENT = (
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/124.0 Safari/537.36"
)

Fetch = Callable[[str], str]


def _fetch(url: str) -> str:
    request = urllib.request.Request(
        url,
        headers={"User-Agent": _USER_AGENT, "Accept-Language": "ru,en;q=0.8"},
    )
    with urllib.request.urlopen(request, timeout=6) as response:  # noqa: S310
        return response.read().decode("utf-8", "replace")


def search_page(query: str) -> str:
    return "https://www.youtube.com/results?search_query=" + urllib.parse.quote_plus(
        query
    )


def first_video_url(query: str, fetch: Fetch = _fetch) -> Optional[str]:
    """Return a watch URL for the top result, or ``None``."""
    try:
        html = fetch(search_page(query))
    except Exception:  # noqa: BLE001 - offline, blocked, timeout
        logger.debug("YouTube search failed", exc_info=True)
        return None
    match = _VIDEO_ID.search(html)
    if match is None:
        return None
    return "https://www.youtube.com/watch?v=" + match.group(1)


__all__ = ["first_video_url", "search_page"]

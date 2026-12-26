"""Discover launchable desktop apps and installed games (Steam, Epic).

Shared by the ``app_launcher`` tool and the activity reminders in voice chat.
Everything here is read-only discovery: parsing Steam/Epic manifests and the
Start Menu. Launching lives in ``app_launcher``.
"""

from __future__ import annotations

import difflib
import json
import logging
import os
import re
import sys
from dataclasses import dataclass
from pathlib import Path
from typing import Dict, Iterable, List, Optional, Tuple

logger = logging.getLogger(__name__)


@dataclass(frozen=True, slots=True)
class Game:
    """An installed game and how to launch it."""

    name: str
    store: str  # "steam" or "epic"
    launch_uri: str
    install_dir: str  # absolute path of the game's folder ("" if unknown)
    app_id: str = ""


# ---------------------------------------------------------------------------
# Name normalisation and spoken aliases
# ---------------------------------------------------------------------------

_TRANSLIT = {
    "а": "a", "б": "b", "в": "v", "г": "g", "д": "d", "е": "e", "ё": "e",
    "ж": "zh", "з": "z", "и": "i", "й": "y", "к": "k", "л": "l", "м": "m",
    "н": "n", "о": "o", "п": "p", "р": "r", "с": "s", "т": "t", "у": "u",
    "ф": "f", "х": "h", "ц": "ts", "ч": "ch", "ш": "sh", "щ": "sch", "ъ": "",
    "ы": "y", "ь": "", "э": "e", "ю": "yu", "я": "ya",
}  # fmt: skip

# Spoken (often Russian) names -> the name to search for. Keys are normalised.
ALIASES: Dict[str, str] = {
    # launchers and apps
    "стим": "steam",
    "steam": "steam",
    "дискорд": "discord",
    "дис": "discord",
    "клод": "claude",
    "клауд": "claude",
    "клоуд": "claude",
    "клаудэ": "claude",
    "эпик": "epic games",
    "эпик геймс": "epic games",
    "эпик геймс лаунчер": "epic games",
    "epic": "epic games",
    "epic games launcher": "epic games",
    "телеграм": "telegram",
    "телеграмм": "telegram",
    "телега": "telegram",
    "тг": "telegram",
    "хром": "chrome",
    "гугл хром": "chrome",
    "браузер": "chrome",
    "google chrome": "chrome",
    "эдж": "edge",
    "проводник": "explorer",
    "блокнот": "notepad",
    "калькулятор": "calculator",
    "спотифай": "spotify",
    "обс": "obs",
    "диспетчер задач": "task manager",
    "настройки": "settings",
    # games
    "кс": "counter-strike 2",
    "кс 2": "counter-strike 2",
    "кска": "counter-strike 2",
    "контра": "counter-strike 2",
    "контр страйк": "counter-strike 2",
    "контр страйк 2": "counter-strike 2",
    "каунтер страйк": "counter-strike 2",
    "каунтер страйк 2": "counter-strike 2",
    "cs": "counter-strike 2",
    "cs 2": "counter-strike 2",
    "cs go": "counter-strike 2",
    "csgo": "counter-strike 2",
    "counter strike": "counter-strike 2",
    "гта": "grand theft auto v",
    "гта 5": "grand theft auto v",
    "гта v": "grand theft auto v",
    "гташка": "grand theft auto v",
    "gta": "grand theft auto v",
    "gta 5": "grand theft auto v",
    "gta v": "grand theft auto v",
    "дота": "dota 2",
    "дота 2": "dota 2",
    "дотка": "dota 2",
    "раст": "rust",
    "майнкрафт": "minecraft",
    "фортнайт": "fortnite",
    "форт": "fortnite",
    "пубг": "pubg",
    "пабг": "pubg",
    "апекс": "apex legends",
    "валорант": "valorant",
    "рдр 2": "red dead redemption 2",
    "рдр": "red dead redemption 2",
    "киберпанк": "cyberpunk 2077",
    "ведьмак": "the witcher 3",
    "яндекс музыка": "яндекс музыка",
    "яндекс музыку": "яндекс музыка",
    "музыка": "яндекс музыка",
    "музыку": "яндекс музыка",
    "yandex music": "яндекс музыка",
    "юбисофт": "ubisoft connect",
    "убисофт": "ubisoft connect",
    "ubisoft": "ubisoft connect",
    "юплей": "ubisoft connect",
    "еа": "ea",
    "ea app": "ea",
    "ориджин": "ea",
    "рокстар": "rockstar games launcher",
    "rockstar": "rockstar games launcher",
    "аризона": "arizona games launcher",
    "вс код": "visual studio code",
    "вскод": "visual studio code",
    "vs code": "visual studio code",
    "ворд": "word",
    "эксель": "excel",
    "ексель": "excel",
    "тимс": "microsoft teams",
    "капкат": "capcut",
    "анидеск": "anydesk",
    "энидеск": "anydesk",
    "нвидиа": "nvidia app",
}


def normalize(text: str) -> str:
    """Lower-case, fold ё, and reduce punctuation to single spaces."""
    text = text.lower().replace("ё", "е")
    text = re.sub(r"[^\w]+", " ", text, flags=re.UNICODE)
    return " ".join(text.split())


def transliterate(text: str) -> str:
    return "".join(_TRANSLIT.get(ch, ch) for ch in text)


_ENDING = re.compile(r"(?:ами|ями|ом|ем|ой|ей|ою|ею|ах|ях|а|я|у|ю|ы|и|е|о)$")


def _stem_phrase(phrase: str) -> str:
    """Strip one Russian case ending from each word of 3+ letters."""
    words = []
    for word in phrase.split():
        if len(word) >= 3 and re.search(r"[а-я]", word):
            stripped = _ENDING.sub("", word)
            word = stripped if len(stripped) >= 2 else word
        words.append(word)
    return " ".join(words)


def search_terms(query: str) -> List[str]:
    """Candidate names for *query*: alias target, the query, its translit."""
    norm = normalize(query)
    terms: List[str] = []
    if norm in ALIASES:
        terms.append(normalize(ALIASES[norm]))
    else:
        # Russian case endings: "стима", "дискорда", "контру", "гту 5"
        stemmed = _stem_phrase(norm)
        for alias, target in ALIASES.items():
            if _stem_phrase(alias) == stemmed:
                terms.append(normalize(target))
                break
    terms.append(norm)
    latin = transliterate(norm)
    if latin != norm:
        terms.append(latin)
    # "5" <-> "v" so "gta 5" matches "grand theft auto v"
    for term in list(terms):
        roman = re.sub(r"\b5\b", "v", term)
        if roman != term:
            terms.append(roman)
    seen: Dict[str, None] = {}
    for term in terms:
        if term:
            seen.setdefault(term, None)
    return list(seen)


# Programs that do the same job under another name: «открой телеграм» must
# open Unigram when that is the Telegram client installed.
FAMILIES: Dict[str, List[str]] = {
    "telegram": [
        "telegram desktop", "unigram", "ayugram", "ayugram desktop", "64gram",
        "kotatogram", "materialgram", "nekogram",
    ],
    "chrome": ["google chrome"],
    "edge": ["microsoft edge"],
    "проводник": ["file explorer", "explorer"],
    "explorer": ["проводник", "file explorer"],
    "file explorer": ["проводник"],
    "whatsapp": ["whatsapp desktop", "whatsapp beta"],
    "vk": ["vk messenger", "вконтакте"],
    "yandex music": ["яндекс музыка"],
    "яндекс музыка": ["yandex music"],
    "word": ["microsoft word"],
    "excel": ["microsoft excel"],
    "powerpoint": ["microsoft powerpoint"],
    "vs code": ["visual studio code"],
    "vscode": ["visual studio code"],
    "obs": ["obs studio"],
}  # fmt: skip


def family_of(query: str) -> List[str]:
    """Other names under which the program the user means may be installed."""
    out: List[str] = []
    for term in search_terms(query):
        out.extend(normalize(n) for n in FAMILIES.get(term, []))
    return out


def best_match(query: str, names: Iterable[str], cutoff: float = 0.6) -> Optional[str]:
    """Return the name in *names* that best matches a spoken *query*."""
    candidates = {normalize(name): name for name in names}
    if not candidates:
        return None
    terms = search_terms(query)
    # 1. exact, 2. whole words, 3. the same program under another name
    #    (Telegram → Unigram), 4. only then similar spelling: otherwise
    #    «телеграм» would be "close enough" to Steam.
    for passes in (terms, family_of(query)):
        for term in passes:
            if term in candidates:
                return candidates[term]
        for term in passes:
            padded = f" {term} "
            contained = [n for n in candidates if padded in f" {n} "]
            if contained:
                return candidates[min(contained, key=len)]
    return _fuzzy_match(query, candidates, cutoff)


def _fuzzy_match(
    query: str, candidates: Dict[str, str], cutoff: float
) -> Optional[str]:
    for term in search_terms(query):
        close = difflib.get_close_matches(term, list(candidates), n=1, cutoff=cutoff)
        if close:
            return candidates[close[0]]
    return None


# ---------------------------------------------------------------------------
# Steam
# ---------------------------------------------------------------------------

_VDF_TOKEN = re.compile(r'"((?:[^"\\]|\\.)*)"|([{}])')


def parse_vdf(text: str) -> dict:
    """Parse Valve's KeyValues text format (libraryfolders.vdf, *.acf)."""
    root: dict = {}
    stack: List[dict] = [root]
    pending_key: Optional[str] = None
    for match in _VDF_TOKEN.finditer(text):
        quoted, brace = match.groups()
        if brace == "{":
            child: dict = {}
            if pending_key is not None:
                stack[-1][pending_key] = child
                pending_key = None
            stack.append(child)
        elif brace == "}":
            if len(stack) > 1:
                stack.pop()
            pending_key = None
        else:
            value = (quoted or "").replace("\\\\", "\\").replace('\\"', '"')
            if pending_key is None:
                pending_key = value
            else:
                stack[-1][pending_key] = value
                pending_key = None
    return root


def steam_root() -> Optional[Path]:
    """Locate the Steam install folder."""
    candidates: List[Path] = []
    if sys.platform == "win32":
        try:
            import winreg

            with winreg.OpenKey(
                winreg.HKEY_CURRENT_USER, r"Software\Valve\Steam"
            ) as key:
                value, _ = winreg.QueryValueEx(key, "SteamPath")
                candidates.append(Path(value))
        except OSError:
            pass
        for env in ("ProgramFiles(x86)", "ProgramFiles"):
            base = os.environ.get(env)
            if base:
                candidates.append(Path(base) / "Steam")
    else:
        home = Path.home()
        candidates += [home / ".steam" / "steam", home / ".local" / "share" / "Steam"]
    for path in candidates:
        if (path / "steamapps").is_dir():
            return path
    return None


def steam_library_dirs(root: Optional[Path] = None) -> List[Path]:
    """All ``steamapps`` folders across Steam libraries."""
    root = root or steam_root()
    if root is None:
        return []
    dirs = [root / "steamapps"]
    vdf = root / "steamapps" / "libraryfolders.vdf"
    try:
        data = parse_vdf(vdf.read_text(encoding="utf-8", errors="replace"))
    except OSError:
        data = {}
    folders = data.get("libraryfolders") or data.get("LibraryFolders") or {}
    for entry in folders.values():
        path = entry.get("path") if isinstance(entry, dict) else entry
        if isinstance(path, str) and path:
            dirs.append(Path(path) / "steamapps")
    unique: Dict[str, Path] = {}
    for d in dirs:
        if d.is_dir():
            unique.setdefault(os.path.normcase(str(d.resolve())), d)
    return list(unique.values())


# Steam "games" that are really tools or runtimes.
_STEAM_NON_GAMES = re.compile(
    r"steamworks|redistributable|proton|steam linux runtime|"
    r"dedicated server|sdk\b|soundtrack",
    re.IGNORECASE,
)


def steam_games(library_dirs: Optional[List[Path]] = None) -> List[Game]:
    games: List[Game] = []
    for lib in library_dirs if library_dirs is not None else steam_library_dirs():
        for manifest in sorted(lib.glob("appmanifest_*.acf")):
            try:
                state = parse_vdf(
                    manifest.read_text(encoding="utf-8", errors="replace")
                )
            except OSError:
                continue
            app = state.get("AppState") or {}
            app_id = str(app.get("appid", "")).strip()
            name = str(app.get("name", "")).strip()
            if not app_id or not name or _STEAM_NON_GAMES.search(name):
                continue
            installdir = str(app.get("installdir", "")).strip()
            games.append(
                Game(
                    name=name,
                    store="steam",
                    launch_uri=f"steam://rungameid/{app_id}",
                    install_dir=str(lib / "common" / installdir) if installdir else "",
                    app_id=app_id,
                )
            )
    return games


# ---------------------------------------------------------------------------
# Epic Games
# ---------------------------------------------------------------------------


def epic_manifest_dir() -> Path:
    base = os.environ.get("ProgramData", r"C:\ProgramData")
    return Path(base) / "Epic" / "EpicGamesLauncher" / "Data" / "Manifests"


def epic_games(manifest_dir: Optional[Path] = None) -> List[Game]:
    games: List[Game] = []
    folder = manifest_dir or epic_manifest_dir()
    if not folder.is_dir():
        return games
    for item in sorted(folder.glob("*.item")):
        try:
            data = json.loads(item.read_text(encoding="utf-8", errors="replace"))
        except (OSError, ValueError):
            continue
        name = str(data.get("DisplayName", "")).strip()
        app_name = str(data.get("AppName", "")).strip()
        if not name or not app_name:
            continue
        categories = data.get("AppCategories") or []
        if categories and "games" not in categories:
            continue
        namespace = str(data.get("CatalogNamespace", "")).strip()
        item_id = str(data.get("CatalogItemId", "")).strip()
        app_ref = (
            f"{namespace}%3A{item_id}%3A{app_name}"
            if namespace and item_id
            else app_name
        )
        games.append(
            Game(
                name=name,
                store="epic",
                launch_uri=(
                    f"com.epicgames.launcher://apps/{app_ref}?action=launch&silent=true"
                ),
                install_dir=str(data.get("InstallLocation", "")).strip(),
                app_id=app_name,
            )
        )
    return games


def installed_games() -> List[Game]:
    games: List[Game] = []
    for finder in (steam_games, epic_games):
        try:
            games.extend(finder())
        except Exception:
            logger.debug("Game discovery failed in %s", finder.__name__, exc_info=True)
    return games


# ---------------------------------------------------------------------------
# Desktop apps
# ---------------------------------------------------------------------------

# Apps that are best opened by a URI or a fixed command.
KNOWN_APPS: Dict[str, Tuple[str, str]] = {
    # normalised name: (display name, target for os.startfile)
    "steam": ("Steam", "steam://open/main"),
    "epic games": ("Epic Games Launcher", "com.epicgames.launcher://"),
    "explorer": ("Проводник", "explorer.exe"),
    "notepad": ("Блокнот", "notepad.exe"),
    "calculator": ("Калькулятор", "calc.exe"),
    "task manager": ("Диспетчер задач", "taskmgr.exe"),
    "settings": ("Параметры Windows", "ms-settings:"),
}


def start_menu_shortcuts() -> Dict[str, Path]:
    """Start Menu shortcut name -> path (user entries win over machine ones)."""
    roots = []
    for env in ("ProgramData", "APPDATA"):
        base = os.environ.get(env)
        if base:
            roots.append(
                Path(base) / "Microsoft" / "Windows" / "Start Menu" / "Programs"
            )
    found: Dict[str, Path] = {}
    for root in roots:
        if not root.is_dir():
            continue
        for lnk in root.rglob("*.lnk"):
            stem = lnk.stem
            if re.search(r"uninstall|удал", stem, re.IGNORECASE):
                continue
            found[stem] = lnk
    return found


def discord_target() -> Optional[str]:
    """Discord installs per user behind its Update.exe launcher."""
    local = os.environ.get("LOCALAPPDATA")
    if not local:
        return None
    update = Path(local) / "Discord" / "Update.exe"
    return str(update) if update.is_file() else None


__all__ = [
    "ALIASES",
    "Game",
    "KNOWN_APPS",
    "best_match",
    "discord_target",
    "epic_games",
    "installed_games",
    "normalize",
    "parse_vdf",
    "search_terms",
    "start_menu_shortcuts",
    "steam_games",
    "steam_library_dirs",
    "steam_root",
]

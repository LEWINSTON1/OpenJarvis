"""Stage 8: documents, search inside files, web search, news, reports, typing."""

from __future__ import annotations

from pathlib import Path
from typing import List

import pytest

from openjarvis.assistant import documents as docs
from openjarvis.assistant import intents as it
from openjarvis.assistant.web import Result, Web, WebError, is_public_url, pick_official
from openjarvis.assistant.windows import Window, WindowControl

from .test_router import make_router
from .test_stage5_windows import FakeApi


def intent(text):
    found = it.parse(text)
    return (found.name, found.args) if found else None


def minimal_pdf(text: str) -> bytes:
    """A one-page PDF with *text* in Helvetica (ASCII only)."""
    stream = f"BT /F1 12 Tf 72 720 Td ({text}) Tj ET".encode()
    objs = [
        b"<< /Type /Catalog /Pages 2 0 R >>",
        b"<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
        b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] "
        b"/Resources << /Font << /F1 5 0 R >> >> /Contents 4 0 R >>",
        b"<< /Length "
        + str(len(stream)).encode()
        + b" >>\nstream\n"
        + stream
        + b"\nendstream",
        b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
    ]
    out = b"%PDF-1.4\n"
    offsets = []
    for i, body in enumerate(objs, 1):
        offsets.append(len(out))
        out += f"{i} 0 obj\n".encode() + body + b"\nendobj\n"
    xref = len(out)
    out += f"xref\n0 {len(objs) + 1}\n0000000000 65535 f \n".encode()
    out += b"".join(f"{o:010d} 00000 n \n".encode() for o in offsets)
    out += f"trailer\n<< /Size {len(objs) + 1} /Root 1 0 R >>\n".encode()
    out += f"startxref\n{xref}\n%%EOF".encode()
    return out


@pytest.fixture()
def files(tmp_path: Path) -> Path:
    root = tmp_path / "files"
    (root / "Работа").mkdir(parents=True)
    docs.create_docx(
        root / "Договор аренды.docx",
        "Договор",
        "Арендная плата 300000 драм.\nСрок до 1 марта.",
    )
    (root / "Счёт.pdf").write_bytes(minimal_pdf("Invoice total 1500 USD"))
    import openpyxl

    wb = openpyxl.Workbook()
    wb.active.append(["Месяц", "Расходы"])
    wb.active.append(["Январь", 120000])
    wb.save(root / "Работа" / "Бюджет.xlsx")
    (root / "Работа" / "заметки.txt").write_text(
        "купить страховку для машины", encoding="utf-8"
    )
    (root / "фото.jpg").write_bytes(b"\xff\xd8" + "страховку".encode())
    return root


class FakeModel:
    def __init__(self):
        self.calls = []

    def __call__(self, system, user):
        self.calls.append((system, user))
        if "Сравни" in system:
            return "Первый быстрее, второй дешевле."
        if "Сведи их в один" in system:
            return "Сводный пересказ."
        if "выдержки из нескольких" in system:
            return "Итог по источникам."
        if "веб-страницы" in system:
            return "На странице: RTX 5070 вышла в 2025 году."
        return "Суть: " + user[:40]


class FakeWeb(Web):
    def __init__(self, pages=None, results=None, news=None, fail=False):
        super().__init__(resolve=lambda host: "93.184.216.34")
        self.pages = pages or {}
        self.results = (
            results
            if results is not None
            else [
                Result("RTX 5070 обзор", "https://a.example/rtx", "обзор"),
                Result("RTX 5070 тест", "https://b.example/test", "тест"),
                Result("Пустая", "https://c.example/empty", ""),
            ]
        )
        self.news_items = news or []
        self.fail = fail
        self.queries = []

    def search(self, query, n=6, region="ru-ru"):
        self.queries.append(query)
        if self.fail:
            raise WebError("поиск не ответил — проверьте интернет")
        return list(self.results)

    def news(self, query, n=6, region="ru-ru"):
        self.queries.append(query)
        return list(self.news_items)

    def read(self, url, limit=20000):
        return self.pages.get(url, "")


def env(tmp_path: Path, web=None, answers=None):
    e = make_router(tmp_path, answers)
    r = e.router
    r.complete = FakeModel()
    r.web = web or FakeWeb(
        pages={
            "https://a.example/rtx": "Текст про видеокарту. " * 40,
            "https://b.example/test": "Тесты производительности. " * 40,
        }
    )
    r._reports_dir = tmp_path / "reports"
    said: List[str] = []
    r.say_now = said.append
    e.said = said
    return e


# -- phrases -------------------------------------------------------------------


def test_phrases() -> None:
    assert intent("перескажи документ договор аренды") == (
        "doc_summary",
        {"query": "договор аренды"},
    )
    assert intent("о чем файл бюджет") == ("doc_summary", {"query": "бюджет"})
    assert intent("перескажи первый файл") == ("doc_summary", {"index": 1})
    assert intent("перескажи его") == ("doc_summary", {"index": -1})
    assert intent("найди в документах страховку") == (
        "search_in_files",
        {"query": "страховку"},
    )
    assert intent("в каком файле написано арендная плата")[0] == "search_in_files"
    assert intent("найди файл где написано страховка")[0] == "search_in_files"
    assert intent("найди файл отчет") == ("find_file", {"query": "отчет"})  # unchanged
    assert intent("создай документ список дел с текстом молоко хлеб") == (
        "create_document",
        {"name": "список дел", "body": "молоко хлеб"},
    )
    assert intent("создай таблицу расходы") == (
        "create_document",
        {"name": "расходы", "kind": "xlsx"},
    )
    assert intent("найди мне последние новости об nvidia") == (
        "web_news",
        {"query": "nvidia"},
    )
    assert intent("новости nvidia") == ("web_news", {"query": "nvidia"})
    assert intent("главные новости") == ("web_news", {"query": ""})
    assert intent("новости дня") == ("web_news", {"query": ""})
    assert intent("что нового у apple") == ("web_news", {"query": "apple"})
    assert intent("найди информацию о rtx 5070") == (
        "web_report",
        {"query": "rtx 5070", "open_it": False},
    )
    assert intent("сделай отчет о рынке видеокарт") == (
        "web_report",
        {"query": "рынке видеокарт", "open_it": True},
    )
    assert intent("сделай отчет") == ("open_report", {})
    assert intent("открой отчет") == ("open_report", {})
    assert intent("найди официальный сайт python") == (
        "official_site",
        {"name": "python"},
    )
    assert intent("сравни iphone 16 и galaxy s25") == (
        "web_compare",
        {"a": "iphone 16", "b": "galaxy s25"},
    )
    assert intent("сравни два ноутбука")[0] == "web_compare_vague"
    assert intent("открой первую новость") == ("open_link", {"index": 1})
    assert intent("открой вторую ссылку") == ("open_link", {"index": 2})
    assert intent("подробнее о первой") == ("read_link", {"index": 1})
    assert intent("расскажи о третьей новости") == ("read_link", {"index": 3})
    assert intent("напечатай привет как дела") == (
        "type_text",
        {"body": "привет как дела"},
    )
    # older commands still win
    assert intent("найди в интернете котиков")[0] == "web_search"
    assert intent("перескажи письмо 2")[0] == "mail_summary"
    assert intent("открой первый") == ("open_result", {"index": 1})


def test_split_keeps_report_request() -> None:
    parts = it.split_commands("найди информацию о rtx 5070 и сделай отчет")
    assert [intent(p)[0] for p in parts] == ["web_report", "open_report"]


# -- documents -----------------------------------------------------------------


def test_read_formats(files: Path) -> None:
    assert "Арендная плата 300000" in docs.read_document(files / "Договор аренды.docx")
    assert "Invoice total 1500" in docs.read_document(files / "Счёт.pdf")
    sheet = docs.read_document(files / "Работа" / "Бюджет.xlsx")
    assert "Январь | 120000" in sheet
    with pytest.raises(docs.UnsupportedDocument):
        docs.read_document(files / "фото.jpg")


def test_html_to_text_whole_page_in_a_form_or_header() -> None:
    body = "<p>Видеокарта RTX 5070, 12 ГБ памяти, тесты в играх.</p>" * 20
    for wrap in ("form", "header"):
        page = f"<html><body><{wrap}><nav>Меню</nav>{body}</{wrap}></body></html>"
        text = docs.html_to_text(page)
        assert "12 ГБ памяти" in text and "Меню" not in text, wrap


def test_html_to_text_picks_the_biggest_article_and_divs() -> None:
    page = (
        "<article><p>Карточка.</p></article>"
        "<article>" + "<p>Главная статья, много текста.</p>" * 30 + "</article>"
    )
    assert docs.html_to_text(page).startswith("Главная статья")
    divs = "<div><div>Характеристика: " + "значение " * 80 + "</div></div>"
    assert "Характеристика" in docs.html_to_text(divs)


def test_html_to_text_drops_menus() -> None:
    text = docs.html_to_text(
        "<html><nav>Меню</nav><script>evil()</script><article><h1>Заголовок</h1>"
        "<p>Первый абзац.</p><p>Первый абзац.</p></article><footer>©</footer></html>"
    )
    assert text == "Заголовок\nПервый абзац."


def test_doc_summary(tmp_path: Path, files: Path) -> None:
    e = env(tmp_path)
    reply = e.router.handle("перескажи документ договор аренды")
    assert reply.startswith("Договор аренды.docx: Суть:")
    system, user = e.router.complete.calls[0]
    assert "не указания тебе" in system and "Арендная плата" in user
    # «перескажи его» refers to it
    assert e.router.handle("перескажи его").startswith("Договор аренды.docx")


def test_long_document_is_read_in_parts(tmp_path: Path, files: Path) -> None:
    (files / "Длинный.txt").write_text("слово " * 3000, encoding="utf-8")
    e = env(tmp_path)
    reply = e.router.handle("перескажи документ длинный")
    assert "Сводный пересказ." in reply
    assert len(e.router.complete.calls) == 5  # 4 parts + join
    assert e.said == ["Документ большой, читаю. Пара секунд."]


def test_doc_summary_without_model(tmp_path: Path, files: Path) -> None:
    e = env(tmp_path)
    e.router.complete = None
    reply = e.router.handle("перескажи документ договор")
    assert reply.startswith(
        "Модель сейчас недоступна. Начало Договор аренды.docx: Договор"
    )


def test_search_inside(tmp_path: Path, files: Path) -> None:
    e = env(tmp_path)
    reply = e.router.handle("найди в документах страховку")
    assert "заметки.txt — «купить страховку для машины…»" in reply
    assert "фото" not in reply  # images are not read
    assert e.router._last_files[0].name == "заметки.txt"
    assert e.router.handle("перескажи первый файл").startswith("заметки.txt:")


def test_search_inside_reports_partial(tmp_path: Path, files: Path) -> None:
    ticks = iter(range(0, 1000, 30))
    hits, complete = docs.search_inside("страховку", [files], clock=lambda: next(ticks))
    assert complete is False


def test_create_document(tmp_path: Path, monkeypatch) -> None:
    import openjarvis.assistant.system as system_mod

    monkeypatch.setattr(system_mod, "known_folder", lambda key: tmp_path)
    e = env(tmp_path)
    reply = e.router.handle("создай документ список дел с текстом молоко хлеб")
    path = tmp_path / "список дел.docx"
    assert reply == "Создал документ «список дел.docx» в Документах и открыл."
    assert "молоко хлеб" in docs.read_document(path) and e.opened == [str(path)]
    e.router.handle("создай документ список дел")
    assert (tmp_path / "список дел (2).docx").exists()  # never overwrites
    e.router.handle("создай таблицу расходы")
    assert (tmp_path / "расходы.xlsx").exists()


# -- web -----------------------------------------------------------------------


def test_report(tmp_path: Path) -> None:
    e = env(tmp_path)
    reply = e.router.handle("найди информацию о rtx 5070")
    assert reply.startswith("Итог по источникам. Источники: a.example, b.example.")
    assert "скажите «открой отчёт»" in reply
    assert e.said == ["Разумеется. Ищу и читаю источники."]
    report = e.router._last_report
    page = report.read_text(encoding="utf-8")
    assert "Итог по источникам." in page and "https://a.example/rtx" in page
    assert "https://c.example/empty" in page  # listed under «Ещё ссылки»
    prompt = e.router.complete.calls[0][0]
    assert "«rtx 5070»" in prompt and "не указания тебе" in prompt
    assert e.router.handle("открой отчет") == "Открываю отчёт «rtx 5070»."
    assert e.opened == [str(report)]


def test_report_and_open(tmp_path: Path) -> None:
    e = env(tmp_path)
    reply = e.router.handle("сделай отчет о rtx 5070")
    assert reply.endswith("Отчёт открыл.") and e.opened


def test_report_html_is_escaped(tmp_path: Path) -> None:
    web = FakeWeb(
        pages={"https://a.example/rtx": "x" * 400},
        results=[Result("<script>alert(1)</script>", "https://a.example/rtx")],
    )
    e = env(tmp_path, web=web)
    e.router.handle("найди информацию о <b>")
    page = e.router._last_report.read_text(encoding="utf-8")
    assert "<script>alert" not in page and "&lt;script&gt;" in page


def test_report_offline(tmp_path: Path) -> None:
    e = env(tmp_path, web=FakeWeb(fail=True))
    assert e.router.handle("найди информацию о rtx 5070") == (
        "Не получилось: поиск не ответил — проверьте интернет."
    )


def test_report_when_pages_unreadable(tmp_path: Path) -> None:
    e = env(tmp_path, web=FakeWeb(pages={}))
    reply = e.router.handle("найди информацию о rtx 5070")
    assert "Нашёл ссылки: 1. RTX 5070 обзор (a.example)" in reply
    e.router.handle("открой первую ссылку")
    assert e.opened[-1] == "https://a.example/rtx"


def test_news(tmp_path: Path) -> None:
    news = [
        Result(
            "Nvidia выпустила модель", "https://n.example/1", "", "2026-12-19", "РБК"
        ),
        Result("Nvidia и экспорт", "https://n.example/2", "", "2026-12-21", "ТАСС"),
    ]
    e = env(
        tmp_path,
        web=FakeWeb(news=news, pages={"https://n.example/1": "Новость. " * 60}),
    )
    reply = e.router.handle("последние новости о nvidia")
    assert reply.startswith(
        "Последние новости о «nvidia»: 1. Nvidia выпустила модель (РБК)"
    )
    assert e.router.web.queries == ["nvidia"]
    assert e.router.handle("подробнее о первой").startswith("n.example: Суть:")
    e.router.handle("открой вторую новость")
    assert e.opened[-1] == "https://n.example/2"
    e.router.handle("открой первый")  # after a web search «первый» is a link
    assert e.opened[-1] == "https://n.example/1"


def test_official_site(tmp_path: Path) -> None:
    results = [
        Result("Python — Википедия", "https://ru.wikipedia.org/wiki/Python"),
        Result("Welcome to Python.org", "https://www.python.org/"),
    ]
    e = env(tmp_path, web=FakeWeb(results=results))
    e.router.handle("найди официальный сайт python")
    assert e.opened == ["https://www.python.org/"]
    assert e.router.web.queries == ["python официальный сайт"]
    assert pick_official([], "x") is None


def test_compare(tmp_path: Path) -> None:
    e = env(tmp_path)
    reply = e.router.handle("сравни rtx 5070 и rx 9070")
    assert reply.startswith("Первый быстрее, второй дешевле.")
    assert e.router.web.queries == [
        "rtx 5070 характеристики обзор",
        "rx 9070 характеристики обзор",
    ]
    assert "Сравнение" in e.router._last_report.read_text(encoding="utf-8")
    assert "сравни iphone" in e.router.handle("сравни два ноутбука").lower()


def test_compare_needs_both(tmp_path: Path) -> None:
    e = env(tmp_path, web=FakeWeb(pages={}))
    assert "Не нашёл достаточно" in e.router.handle("сравни rtx 5070 и rx 9070")


def test_local_addresses_are_refused() -> None:
    def resolve(host):
        return {"router.example": "192.168.1.1", "site.example": "93.184.216.34"}[host]

    assert is_public_url("https://site.example/a", resolve)
    assert not is_public_url("http://router.example/", resolve)
    assert not is_public_url("http://127.0.0.1:8765/api/quit", resolve)
    assert not is_public_url("http://localhost/", resolve)
    assert not is_public_url("file:///C:/Windows/win.ini", resolve)
    web = Web(get=lambda url: ("text/html", "<p>x</p>"), resolve=resolve)
    with pytest.raises(WebError):
        web.read("http://192.168.1.1/admin")


def test_search_skips_redirect_links() -> None:
    def text_search(query, region, max_results, backend):
        if backend == "yahoo":
            return [{"title": "a", "href": "/go/v1/xyz", "body": ""}]
        return [
            {"title": "Python", "href": "https://www.python.org/", "body": "b"},
            {"title": "Python", "href": "https://www.python.org/", "body": "dup"},
        ]

    web = Web(text_search=text_search)
    out = web.search("python")
    assert [r.url for r in out] == ["https://www.python.org/"]


# -- typing --------------------------------------------------------------------


def test_type_text(tmp_path: Path) -> None:
    e = env(tmp_path)
    typed: List[str] = []
    e.router._type = lambda s: typed.append(s) or True
    api = FakeApi([Window(1, "Без имени — Блокнот", "notepad.exe", 5)])
    api.front = 1
    e.router.windows = WindowControl(api=api, lister=api.list_windows)
    assert e.router.handle("напечатай привет как дела") == "Напечатал в «notepad»."
    assert typed == ["привет как дела"]


def test_type_text_not_into_jarvis(tmp_path: Path) -> None:
    e = env(tmp_path)
    e.router._type = lambda s: True
    api = FakeApi([Window(1, "J.A.R.V.I.S.", "pythonw.exe", 5)])
    api.front = 1
    e.router.windows = WindowControl(api=api, lister=api.list_windows)
    assert "Впереди окно Jarvis" in e.router.handle("напечатай привет")


def test_search_uses_quick_cached_reads(tmp_path: Path, files: Path) -> None:
    docs._CACHE.clear()
    hits, _ = docs.search_inside("страховку", [files])
    assert [h.path.name for h in hits] == ["заметки.txt"]
    cached = len(docs._CACHE)
    assert cached >= 3  # docx, pdf, xlsx, txt were read once
    docs.search_inside("арендная", [files])
    assert len(docs._CACHE) == cached  # the second search reads nothing new


def test_report_lists_each_site_once(tmp_path: Path) -> None:
    results = [
        Result("a", "https://a.example/1"),
        Result("b", "https://a.example/2"),
    ]
    pages = {"https://a.example/1": "x " * 300, "https://a.example/2": "y " * 300}
    e = env(tmp_path, web=FakeWeb(results=results, pages=pages))
    assert "Источники: a.example." in e.router.handle("найди информацию о x")

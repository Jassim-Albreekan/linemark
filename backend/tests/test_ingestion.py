import html
import io
import itertools
import re
import time
import zipfile
from pathlib import Path

import docx
import pytest

from app.config import settings
from app.ingestion import chunk, extract
from app.ingestion.extract import BadFile, Block
from app.ingestion.normalize import display_text, language, search_text
from app.ingestion.read import read

FIXTURES = Path(__file__).parent / "fixtures"


def pdf(name):
    return (FIXTURES / f"{name}.pdf").read_bytes()


def words(text):
    return search_text(text).split()


def word_file():
    d = docx.Document()
    d.add_heading("دليل الموظف", 1)
    d.add_paragraph("تبدأ ساعات العمل الساعة 8:00 صباحًا. وتنتهي الساعة 5:00 مساءً.")
    d.add_heading("Expenses", 2)
    d.add_paragraph("Submit receipts within 10 days.")
    table = d.add_table(2, 2)
    for cell, text in zip((c for r in table.rows for c in r.cells), ["City", "Daily rate", "Riyadh", "300 SAR"]):
        cell.text = text
    out = io.BytesIO()
    d.save(out)
    return out.getvalue()


@pytest.mark.parametrize("name", ["leave_ar", "safety_en", "prices_ar"])
def test_pdf_text_equals_the_original(name):
    page = (FIXTURES / f"{name}.html").read_text(encoding="utf-8")
    body = re.sub(r"<title>.*?</title>|<style>.*?</style>", "", page, flags=re.DOTALL)
    original = html.unescape(re.sub(r"<[^>]+>", " ", body))
    assert words(" ".join(b.text for b in extract.extract(pdf(name)).blocks)) == words(original)


DEMO = Path(__file__).resolve().parents[2] / "eval" / "documents"


@pytest.mark.parametrize("name", sorted(p.name for p in DEMO.iterdir() if p.is_file()))
def test_every_word_of_the_demo_documents_is_read_correctly(name):
    source = DEMO / "source" / (name + ".md" if name.endswith((".pdf", ".docx")) else name)
    original = re.sub(r"^---$|^#+ |\|", " ", source.read_text(encoding="utf-8"), flags=re.MULTILINE)
    text = " ".join(b.text for b in extract.extract((DEMO / name).read_bytes()).blocks)
    assert words(text.replace("|", " ")) == words(original)


def test_pdf_pages_and_headings():
    blocks = extract.extract(pdf("leave_ar")).blocks
    assert [(b.text, b.page) for b in blocks if b.heading] == [
        ("سياسة الإجازات", 1), ("الإجازة السنوية", 1), ("الإجازة المرضية", 1), ("إجازة الأمومة", 2)]
    assert "إجازة أمومة مدتها اثنا عشر أسبوعاً" in blocks[-1].text and blocks[-1].page == 2


def test_arabic_letter_shapes_become_normal_letters():
    text = extract.extract(pdf("shapes_ar")).blocks[0].text
    assert text == "تلتزم الشركة بتسليم المعدات خلال 48 ساعة. لا يجوز إلغاء الطلب بعد التسليم."


def test_word_file_with_table():
    blocks = extract.extract(word_file()).blocks
    assert [b.text for b in blocks] == [
        "دليل الموظف", "تبدأ ساعات العمل الساعة 8:00 صباحًا. وتنتهي الساعة 5:00 مساءً.", "Expenses",
        "Submit receipts within 10 days.", "City | Daily rate", "Riyadh | 300 SAR"]
    assert [b.heading for b in blocks] == [True, False, True, False, False, False]


@pytest.mark.parametrize("encoding", ["utf-8", "utf-8-sig", "utf-16"])
def test_text_file(encoding):
    data = "# الدعم\n\nنحن هنا\nلمساعدتك.\n\n- One\n- Two\n".encode(encoding)
    assert [(b.text, b.heading) for b in extract.extract(data).blocks] == [
        ("الدعم", True), ("نحن هنا لمساعدتك.", False), ("- One", False), ("- Two", False)]


def zip_with(name, data):
    out = io.BytesIO()
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr(name, data)
    return out.getvalue()


@pytest.mark.parametrize("data, code", [
    (b"%PDF-1.7 this is not a pdf", "unreadable_file"),
    (b"PK\x03\x04 broken", "unreadable_file"),
    (b"\x89PNG\r\n\x1a\n\x00\x00", "unsupported_type"),
    (b"\xff\xd8\xff\xe0 jpeg", "unsupported_type"),
    (b"   \n ", "empty_file"),
    (zip_with("xl/workbook.xml", b"<x/>"), "unsupported_type"),
    (zip_with("word/document.xml", b"<w"), "unreadable_file"),
    (zip_with("word/document.xml", b"0" * (settings.max_unpacked_bytes + 1)), "too_long"),
    (b"word " * (settings.max_text_chars // 5 + 1), "too_long"),
])
def test_bad_files(data, code):
    with pytest.raises(BadFile) as e:
        extract.extract(data)
    assert e.value.code == code


@pytest.mark.parametrize("name, code", [("scanned", "scanned"), ("locked", "password_protected")])
def test_bad_pdfs(name, code):
    with pytest.raises(BadFile) as e:
        extract.extract(pdf(name))
    assert e.value.code == code


def test_search_text_is_the_same_for_different_spellings():
    assert search_text("إِجَازَةُ الأمـــومةِ إلى ١٢ أسبوعًا") == "اجازة الامومة الي 12 اسبوعا"
    assert search_text("ﻻ ﺷﻲﺀ") == "لا شيء"


def test_language():
    assert language("الموظف يستخدم Atlas") == "ar"
    assert language("The word إجازة means leave") == "en"
    assert language("12345 --") == "other"
    assert language("Сотрудник имеет право") == "other"


def test_sentences():
    assert chunk.sentences("Go to gate no. 3 first. Use steel, e.g. cables! هل هذا صحيح؟ نعم؛ وهذا أيضًا. The end") == [
        "Go to gate no. 3 first.", "Use steel, e.g. cables!", "هل هذا صحيح؟", "نعم؛", "وهذا أيضًا.", "The end"]
    assert chunk.sentences("1. We open at 8. Then we work.") == ["1. We open at 8.", "Then we work."]
    assert chunk.sentences("It costs 2.5 SAR. Next.") == ["It costs 2.5 SAR.", "Next."]


def test_chunks_keep_every_sentence_whole_and_in_order():
    blocks = [Block(f"Heading {i}", i + 1, True) if i % 7 == 0 else
              Block(" ".join(f"Block {i} sentence {j} has a few more words in it." for j in range(12)), i + 1)
              for i in range(30)]
    chunks = chunk.split(blocks)
    expected = [s for b in blocks for s in ([b.text] if b.heading else chunk.sentences(b.text))]
    seen = list(dict.fromkeys(s for c in chunks for s in c.sentences))
    assert seen == expected
    assert all(chunk.tokens(c.content) <= settings.chunk_tokens + len(c.sentences) for c in chunks)
    assert all(len(c.pages) == len(c.sentences) for c in chunks)
    # Chunks cut by size overlap a little. A chunk never ends with a heading.
    assert any(b.sentences[0] in a.sentences for a, b in itertools.pairwise(chunks))
    assert not any(c.sentences[-1].startswith("Heading") for c in chunks)


def test_text_without_punctuation_is_cut_between_words():
    text = " ".join(f"word{i}" for i in range(3000))
    chunks = chunk.split([Block(text)])
    assert " ".join(s for c in chunks for s in c.sentences) == text
    assert all(chunk.tokens(c.content) <= settings.chunk_tokens + 1 for c in chunks)
    assert chunk.split([Block("x" * 10_000)])  # one endless word


def word_with_span(span: int) -> bytes:
    document = docx.Document()
    cell = document.add_table(rows=1, cols=1).cell(0, 0)
    cell.text = "x"
    cell._tc.grid_span = span
    out = io.BytesIO()
    document.save(out)
    return out.getvalue()


def test_harmful_files_are_quick():
    started = time.perf_counter()
    assert chunk.split([Block("see a. " * 100_000)])  # no real sentence end
    chunk.split([Block("Go now. " * 50_000, heading=True), Block("Then stop. " * 50_000)])
    assert len(extract.extract(b"a\n" * 500_000).blocks) == 1
    with pytest.raises(BadFile):
        extract.extract(word_with_span(20_000_000))
    assert time.perf_counter() - started < 20


async def test_a_file_that_takes_too_long_is_stopped(monkeypatch):
    monkeypatch.setattr(settings, "read_seconds", 0.05)
    with pytest.raises(BadFile) as e:
        await read(b"Some text.")
    assert e.value.code == "too_long"


async def test_reading_in_its_own_process_gives_the_same_passages(monkeypatch):
    monkeypatch.setattr(settings, "chunk_tokens", 100)  # settings of this process must arrive there
    chunks, pages = await read(pdf("leave_ar"))
    assert chunks == chunk.split(extract.extract(pdf("leave_ar")).blocks) and pages
    with pytest.raises(BadFile) as e:
        await read(b"   ")
    assert e.value.code == "empty_file"


def test_halves_of_an_emoji():
    assert [b.text for b in extract.extract(pdf("emoji")).blocks] == [
        "Well done \U0001f600 team. Open at 8.", "أحسنتم \U0001f600 جميعًا في العمل."]
    assert display_text("ok \ud83d\ude00!") == "ok \U0001f600!"
    display_text("lone \ud83d half").encode()

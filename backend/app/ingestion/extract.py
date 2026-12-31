"""Turns a file into blocks of text (headings and paragraphs) with their page numbers."""

import ctypes
import io
import itertools
import math
import re
import statistics
import threading
import unicodedata
import zipfile
from collections import Counter
from dataclasses import dataclass

import docx
import pypdfium2 as pdfium
from pypdfium2 import raw

from ..config import settings
from .normalize import display_text

PDF = "application/pdf"
DOCX = "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
TEXT = "text/plain"

# PDFium is not thread-safe, so only one PDF is read at a time.
_pdfium_lock = threading.Lock()


class BadFile(Exception):
    """The file itself is the problem, so trying again does not help."""

    def __init__(self, code: str):
        super().__init__(code)
        self.code = code


@dataclass
class Block:
    text: str
    page: int | None = None
    heading: bool = False


@dataclass
class Extracted:
    blocks: list[Block]
    page_count: int | None


def detect_type(data: bytes) -> str:
    """The real type, from the content. The file name proves nothing."""
    if data.startswith(b"%PDF-"):
        return PDF
    if data.startswith(b"PK\x03\x04"):
        _check_docx(data)
        return DOCX
    _decode(data)
    return TEXT


def check(data: bytes) -> tuple[str, int | None]:
    """The quick checks during the upload. Returns the type and the number of pages."""
    kind = detect_type(data)
    if kind != PDF:
        return kind, None
    with _pdfium_lock:
        pdf = _open_pdf(data)
        try:
            return kind, len(pdf)
        finally:
            pdf.close()


def extract(data: bytes) -> Extracted:
    kind = detect_type(data)
    result = {PDF: _pdf, DOCX: _docx, TEXT: _text}[kind](data)
    result.blocks = [b for b in result.blocks if b.text.strip()]
    if not result.blocks:
        raise BadFile("scanned" if kind == PDF else "empty_file")
    if sum(len(b.text) for b in result.blocks) > settings.max_text_chars:
        raise BadFile("too_long")
    return result


# ---------- PDF ----------

@dataclass
class _Line:
    text: str
    size: float
    left: float
    right: float
    y: float


def _open_pdf(data: bytes) -> pdfium.PdfDocument:
    try:
        pdf = pdfium.PdfDocument(data)
    except pdfium.PdfiumError as e:
        locked = getattr(e, "err_code", None) == raw.FPDF_ERR_PASSWORD or "password" in str(e).lower()
        raise BadFile("password_protected" if locked else "unreadable_file") from None
    if not len(pdf) or len(pdf) > settings.max_pages:
        code = "too_many_pages" if len(pdf) else "unreadable_file"
        pdf.close()
        raise BadFile(code)
    return pdf


def _pdf(data: bytes) -> Extracted:
    pages: list[list[_Line]] = []
    room = settings.max_text_chars  # checked before each page is read, because reading is slow
    with _pdfium_lock:
        pdf = _open_pdf(data)
        try:
            for i in range(len(pdf)):
                page = pdf[i]
                lines = _page_lines(page, room)
                room -= sum(len(line.text) for line in lines)
                if sum(len(line.text) for line in lines) < 20 and _is_mostly_image(page):
                    raise BadFile("scanned")
                pages.append(lines)
                page.close()
        except pdfium.PdfiumError:
            raise BadFile("unreadable_file") from None
        finally:
            pdf.close()

    sizes = Counter()
    for line in (line for lines in pages for line in lines):
        sizes[round(line.size)] += len(line.text)
    body = sizes.most_common(1)[0][0] if sizes else 0
    blocks = [b for n, lines in enumerate(pages, 1) for b in _join_lines(lines, n, body)]
    return Extracted(blocks, len(pages))


def _is_mostly_image(page: pdfium.PdfPage) -> bool:
    width, height = page.get_size()
    for image in page.get_objects(filter=[raw.FPDF_PAGEOBJ_IMAGE], max_depth=3):
        left, bottom, right, top = image.get_bounds()
        if (right - left) * (top - bottom) > 0.4 * width * height:
            return True
    return False


@dataclass
class _Char:
    text: str
    x: float  # start of the letter on its line
    y: float  # height of the line it stands on
    left: float
    right: float
    size: float


def _page_lines(page: pdfium.PdfPage, room: int) -> list[_Line]:
    text_page = page.get_textpage()
    if text_page.count_chars() > room:
        raise BadFile("too_long")
    chars: list[_Char | None] = []  # None marks the end of a line
    x, y, box, matrix = ctypes.c_double(), ctypes.c_double(), raw.FS_RECTF(), raw.FS_MATRIX()
    for i in range(text_page.count_chars()):
        code = raw.FPDFText_GetUnicode(text_page, i)
        if code in (0x02, 0xFFFE):  # PDFium's own sign for a hyphen at the end of a line
            code = ord("-")
        if 0xD800 <= code < 0xE000 and chars and chars[-1] and 0xD800 <= ord(chars[-1].text) < 0xE000:
            # The other half of an emoji. PDFium on Windows returns two, in Arabic text the second one first.
            high, low = sorted((code, ord(chars[-1].text)))
            if high < 0xDC00 <= low:
                chars[-1].text = chr(0x10000 + ((high - 0xD800) << 10) + low - 0xDC00)
                continue
        if code in (10, 13):
            chars.append(None)
            continue
        raw.FPDFText_GetCharOrigin(text_page, i, x, y)
        raw.FPDFText_GetLooseCharBox(text_page, i, box)
        raw.FPDFText_GetMatrix(text_page, i, matrix)
        # The size as printed: many programs write a larger font and scale it down.
        size = raw.FPDFText_GetFontSize(text_page, i) * math.hypot(matrix.c, matrix.d) or 1.0
        chars.append(_Char(chr(code), x.value, y.value, box.left, box.right, size))
    text_page.close()

    if any(c and _is_rtl(c.text) for c in chars):
        return _lines_by_position([c for c in chars if c and not c.text.isspace()])
    # Without Arabic, PDFium's own order is right, also for pages with several columns.
    lines, current = [], []
    for c in [*chars, None]:
        if c:
            current.append(c)
        elif current:
            lines.append(_make_line("".join(c.text for c in current), current))
            current = []
    return lines


def _make_line(text: str, chars: list[_Char]) -> _Line:
    visible = [c for c in chars if not c.text.isspace()] or chars
    size = Counter(round(c.size, 1) for c in visible).most_common(1)[0][0]
    return _Line(" ".join(display_text(text).split()), size,
                 min(c.left for c in visible), max(c.right for c in visible),
                 statistics.median(c.y for c in visible))


def _is_rtl(char: str) -> bool:
    return unicodedata.bidirectional(char[0]) in ("R", "AL")


def _lines_by_position(chars: list[_Char]) -> list[_Line]:
    """Rebuilds the reading order from where each letter stands on the page.

    PDFs store letters in the order they were drawn. For Arabic that is often left to right, and PDFium then
    returns some words reversed.
    Known limit: a row is read across the whole page, so two Arabic columns side by side get mixed. Split at
    wide gaps if real files need it.
    """
    # Marks (and letters that share a shape with one) can stand above or below the line, so they join last.
    marked = {(c.x, c.y) for c in chars if unicodedata.combining(c.text)}
    lines: list[list[_Char]] = []
    for c in sorted(chars, key=lambda c: ((c.x, c.y) in marked, -c.y)):
        if (c.x, c.y) in marked and lines:
            min(lines, key=lambda line: abs(line[0].y - c.y)).append(c)
        elif lines and abs(lines[-1][0].y - c.y) < 0.4 * c.size:
            lines[-1].append(c)
        else:
            lines.append([c])
    return [_make_line(_read_line(line), line) for line in lines]


_NARROW, _WIDE = "اأإآلبتثنيئ", "سشصضطظ"


def _read_line(chars: list[_Char]) -> str:
    """One printed row, turned into text in reading order."""
    marks = [c for c in chars if unicodedata.combining(c.text)]
    # Several letters can share one shape (لا, ريال) and then one start. PDFium splits the box between them.
    letters = sorted((c for c in chars if not unicodedata.combining(c.text)), key=lambda c: (c.x, c.left))
    if not letters:
        return ""
    marked = {(m.x, m.y) for m in marks}
    cells: list[str] = []  # one per letter, from left to right as printed
    places: list[tuple[int, float]] = []  # which cell stands where, for the marks
    previous = None
    for c in letters:
        if previous and (c.x, c.left) == (previous.x, previous.left) and "ل" in (previous.text, c.text):
            cells[-1] = "ل" + (c.text if previous.text == "ل" else previous.text)  # no split boxes: lam comes first
            previous = c
            continue
        if previous:
            # A mark such as the tanween in "أسبوعًا" can stand between two letters. That is not a gap.
            end = previous.right + sum(
                m.right - m.left for m in marks if previous.right <= (m.left + m.right) / 2 <= c.left)
            if (previous.x, previous.y) in marked:
                # Chrome's PDFs give the box of the mark here, not of the letter, so use a usual letter width.
                width = 0.27 if previous.text in _NARROW else 0.8 if previous.text in _WIDE else 0.5
                end = max(end, previous.x + width * previous.size)
            # Measured: letters of one word are up to 0.17 of the font size apart, words at least 0.28.
            if c.left - end > 0.22 * c.size:
                cells.append(" ")
        places.append((len(cells), (c.left + c.right) / 2))
        cells.append(c.text)
        previous = c
    for mark in marks:
        at, _ = min(places, key=lambda p: abs(p[1] - (mark.left + mark.right) / 2))
        cells[at] += mark.text
    return _printed_to_reading_order(cells)


def _kind(cell: str) -> str:
    direction = unicodedata.bidirectional(cell[0])
    if direction in ("R", "AL"):
        return "R"
    if direction == "L":
        return "L"
    if direction in ("EN", "AN"):
        return "N"
    return "s" if cell[0] in ".,:/٫٬-" else "%" if cell[0] in "%٪" else "$" if cell[0] in "$€£#+" else "_"


# Pieces that run left to right inside Arabic: "Atlas HR", "FL-250", "9:00", "15%".
_LTR_PIECE = re.compile(r"N*L(?:[LNs%$_]*[LN%])?|[$]?N(?:s?N)*[%$]?")
_RTL_PIECE = re.compile(r"R(?:[RNs%$_]*[RN])?")


def _printed_to_reading_order(cells: list[str]) -> str:
    kinds = "".join(map(_kind, cells))
    if kinds.count("R") >= kinds.count("L"):
        text = _rtl_part(cells, kinds)
    else:
        text = "".join(cells)
        if "R" in kinds:
            out, done = [], 0
            for m in _RTL_PIECE.finditer(kinds):
                out += [*cells[done:m.start()], _rtl_part(cells[m.start():m.end()], m[0])]
                done = m.end()
            text = "".join([*out, *cells[done:]])
    for opening, closing in ("()", "[]", "«»"):
        # Some PDFs name the bracket by its shape, others by its meaning. Turn them if they open the wrong way.
        if closing in text and text.find(closing) < (text.find(opening) if opening in text else len(text)):
            text = text.translate(str.maketrans(opening + closing, closing + opening))
    return text


def _rtl_part(cells: list[str], kinds: str) -> str:
    out, done = [], 0
    for m in _LTR_PIECE.finditer(kinds):
        out += [*cells[done:m.start()], "".join(cells[m.start():m.end()])]
        done = m.end()
    return "".join(reversed([*out, *cells[done:]]))


_LIST_ITEM = re.compile(r"^(?:[•●▪◦*–-]|\(?[\d٠-٩]{1,2}[.)-])\s")


def _join_lines(lines: list[_Line], page: int, body: float) -> list[Block]:
    """Joins wrapped lines back into paragraphs. A line that ends early ends its paragraph."""
    lines = [line for line in lines if line.text]
    if not lines:
        return []
    width = max(line.right for line in lines) - min(line.left for line in lines)
    steps = [a.y - b.y for a, b in itertools.pairwise(lines) if a.y > b.y]
    usual_step = statistics.median(steps) if steps else 0
    blocks: list[Block] = []
    previous = None
    for line in lines:
        heading = line.size >= 1.15 * body and len(line.text) <= 150
        wrapped = (
            previous is not None
            and blocks[-1].heading == heading
            and abs(previous.size - line.size) < 0.6
            and previous.right - previous.left > 0.8 * width
            and previous.y - line.y < 1.35 * usual_step
            and not _LIST_ITEM.match(line.text)
        )
        if wrapped:
            joiner = "" if re.search(r"[A-Za-z]-$", blocks[-1].text) else " "
            blocks[-1].text += joiner + line.text
        else:
            blocks.append(Block(line.text, page, heading))
        previous = line
    return blocks


# ---------- Word and text ----------

def _check_docx(data: bytes) -> None:
    try:
        with zipfile.ZipFile(io.BytesIO(data)) as z:
            if "word/document.xml" not in z.namelist():
                raise BadFile("unsupported_type")
            # A tiny zip can unpack to many gigabytes.
            if len(z.infolist()) > 5000 or sum(f.file_size for f in z.infolist()) > settings.max_unpacked_bytes:
                raise BadFile("too_long")
    except zipfile.BadZipFile:
        raise BadFile("unreadable_file") from None


def _docx(data: bytes) -> Extracted:
    try:
        document = docx.Document(io.BytesIO(data))
        blocks = []
        for item in document.iter_inner_content():
            if isinstance(item, docx.table.Table):
                for row in item.rows:
                    if any(tc.grid_span > 100 for tc in row._tr.tc_lst):  # python-docx copies it that many times
                        raise BadFile("unreadable_file")
                    cells = list(dict.fromkeys(" ".join(c.text.split()) for c in row.cells))  # merged cells repeat
                    blocks.append(Block(display_text(" | ".join(c for c in cells if c))))
            else:
                style = (item.style.name if item.style else "") or ""
                blocks.append(Block(" ".join(display_text(item.text).split()),
                                    heading=style.startswith(("Heading", "Title"))))
    except BadFile:
        raise
    except Exception:  # noqa: BLE001 - python-docx raises many kinds of errors for damaged files
        raise BadFile("unreadable_file") from None
    return Extracted(blocks, None)


def _decode(data: bytes) -> str:
    try:
        text = data.decode("utf-16" if data[:2] in (b"\xff\xfe", b"\xfe\xff") else "utf-8-sig")
    except UnicodeDecodeError:
        raise BadFile("unsupported_type") from None
    if "\x00" in text:
        raise BadFile("unsupported_type")
    return text


def _text(data: bytes) -> Extracted:
    text = _decode(data)
    if len(text) > settings.max_text_chars:
        raise BadFile("too_long")
    blocks: list[tuple[list[str], bool]] = []  # lines, is it a heading
    new = True
    for line in display_text(text.replace("\r\n", "\n").replace("\t", " ")).split("\n"):
        line = line.strip()
        if not line or re.fullmatch(r"[|:\-\s=]+", line):  # empty, or the ruler of a Markdown table
            new = True
        elif m := re.match(r"#{1,6}\s+(.+)", line):
            blocks.append(([m[1].strip("# ")], True))
            new = True
        elif new or _LIST_ITEM.match(line) or line.startswith("|"):
            blocks.append(([line.strip("| ") if line.startswith("|") else line], False))
            new = False
        else:
            blocks[-1][0].append(line)
    return Extracted([Block(" ".join(lines), heading=heading) for lines, heading in blocks], None)

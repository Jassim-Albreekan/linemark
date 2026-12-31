"""Makes the demo files in eval/documents from the text in eval/documents/source.

Run: cd backend && uv run python ../scripts/build_documents.py
"name.pdf.md" becomes a PDF (printed with Microsoft Edge), "name.docx.md" a Word file, others are copied.
"---" starts a new page.
"""

import html
import shutil
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import docx

ROOT = Path(__file__).resolve().parent.parent / "eval" / "documents"
EDGE = r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe"
STYLE = """@page { size: A4; margin: 22mm }
body { font-family: "Segoe UI", Tahoma, Arial; font-size: 12.5pt; line-height: 1.65 }
h1 { font-size: 23pt } h2 { font-size: 16pt; margin-top: 22pt } .new { page-break-before: always }
table { border-collapse: collapse } td { border: 1px solid #999; padding: 5px 14px }"""


def rows(line: str) -> list[str]:
    return [cell.strip() for cell in line.strip("| ").split("|")]


def to_html(text: str, arabic: bool) -> str:
    out, table, new_page = [], False, False
    for line in text.splitlines():
        if table and not line.startswith("|"):
            out.append("</table>")
            table = False
        if line == "---":
            new_page = True
        elif line.startswith("#"):
            level = line.count("#", 0, 2)
            out.append(f'<h{level}{" class=new" * new_page}>{html.escape(line.strip("# "))}</h{level}>')
            new_page = False
        elif line.startswith("|"):
            if not table:
                out.append("<table>")
                table = True
            out.append("<tr>" + "".join(f"<td>{html.escape(c)}</td>" for c in rows(line)) + "</tr>")
        elif line:
            out.append(f"<p>{html.escape(line)}</p>")
    language = 'lang="ar" dir="rtl"' if arabic else 'lang="en"'
    return f'<!doctype html><html {language}><meta charset="utf-8"><style>{STYLE}</style>{"".join(out)}</html>'


def to_pdf(text: str, arabic: bool, target: Path) -> None:
    with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as folder:
        page = Path(folder) / "page.html"
        page.write_text(to_html(text, arabic), encoding="utf-8")
        made = Path(folder) / "out.pdf"
        subprocess.run([EDGE, "--headless=new", "--disable-gpu", f"--user-data-dir={folder}/profile",
                        "--no-pdf-header-footer", f"--print-to-pdf={made}", page.as_uri()],
                       check=True, capture_output=True, timeout=60)
        shutil.copy(made, target)


def to_docx(text: str, target: Path) -> None:
    document = docx.Document()
    for line in text.splitlines():
        if line.startswith("#"):
            document.add_heading(line.strip("# "), line.count("#", 0, 2))
        elif line:
            document.add_paragraph(line)
    document.save(target)


def build(source: Path) -> str:
    text = source.read_text(encoding="utf-8")
    arabic = any("\u0600" <= c <= "\u06ff" for c in source.name)
    if source.name.endswith(".pdf.md"):
        target = ROOT / source.name.removesuffix(".md")
        to_pdf(text, arabic, target)
    elif source.name.endswith(".docx.md"):
        target = ROOT / source.name.removesuffix(".md")
        to_docx(text, target)
    else:
        target = ROOT / source.name
        shutil.copy(source, target)
    return target.name


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    with ThreadPoolExecutor(4) as pool:
        print("\n".join(pool.map(build, sorted((ROOT / "source").iterdir()))))

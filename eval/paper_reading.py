"""How well the app reads paper: example documents become bad photos, lib/rag/clean.dart cleans them, Tesseract reads them.

Needs numpy, opencv-python-headless, pypdfium2, pillow and tesserocr. Run it from the folder of the app:
    python eval/paper_reading.py [folder for the photos]
"""

import json
import re
import shutil
import subprocess
import sys
import tempfile
import unicodedata
from pathlib import Path

import cv2
import numpy as np
import pypdfium2 as pdfium
import tesserocr
from PIL import Image

DPI = 200
DOCUMENTS = {
    "English text": ["hr-policy.pdf", "product-guide.pdf"],
    "Arabic text": ["دليل الموظف الجديد.pdf", "سلامة الرافعات الشوكية.pdf", "سياسة الإجازات.pdf"],
    "Arabic price table": ["قائمة الأسعار.pdf"],
}
MAIN = """
import 'dart:io';
import 'clean.dart';

void main(List<String> arguments) {
  final watch = Stopwatch()..start();
  for (var i = 0; i < arguments.length; i += 3) {
    final page = File('${arguments[i]}.bgra').readAsBytesSync();
    File('${arguments[i]}.gray').writeAsBytesSync(clean(page, int.parse(arguments[i + 1]), int.parse(arguments[i + 2])));
  }
  print('cleaned in ${watch.elapsedMilliseconds * 3 ~/ arguments.length} ms a page');
}
"""
random = np.random.default_rng(1)
MODELS = "android/app/src/main/assets/tessdata/"


def read_page(gray, both, english):
    """The same two steps as in PaperReader.kt and lib/Providers/paper_reader.dart."""
    image = Image.fromarray(gray)
    for reader in (both, english):
        reader.SetImage(image)
        reader.SetSourceResolution(DPI)
    both.Recognize()
    level, found = tesserocr.RIL.WORD, []
    for word in tesserocr.iterate_level(both.GetIterator(), level):
        found.append((re.sub("[\u200e\u200f\u202a-\u202e\u2066-\u2069]", "", word.GetUTF8Text(level)), word.BoundingBox(level)))
    arabic = any(re.search("[\u0620-\u064a]", text) for text, _ in found)
    read = []
    for text, (left, top, right, bottom) in found:
        if arabic and re.search("[0-9]", text):
            left, right = whole_number(gray, left, top, right, bottom)
            x, y = max(0, left - 6), max(0, top - 6)
            english.SetRectangle(x, y, min(gray.shape[1], right + 6) - x, min(gray.shape[0], bottom + 6) - y)
            again = english.GetUTF8Text().strip()
            number = re.search("[0-9]", again) and not re.search("[a-z]", again)
            if english.MeanTextConf() >= 60 and number and not re.search("[٠-٩]", text):
                text = again
        # Here, unlike on Android, a single Arabic word comes back to front.
        read.append(text[::-1] if re.search("[\u0620-\u064a]", text) else text)
    return " ".join(read)


def whole_number(gray, left, top, right, bottom):
    ink, gap = (gray[top:bottom] < 128).any(axis=0), max(2, (bottom - top) // 4)
    while (found := np.flatnonzero(ink[max(0, left - gap) : left])).size:
        left = max(0, left - gap) + int(found[0])
    while (found := np.flatnonzero(ink[right : right + gap])).size:
        right += int(found[-1]) + 1
    return left, right


def words(text):
    text = re.sub("[\u064b-\u0652\u0640]", "", unicodedata.normalize("NFKC", text))
    return set(re.findall(r"\w+", text.translate(str.maketrans("٠١٢٣٤٥٦٧٨٩أإآ", "0123456789ااا")).lower()))


def photo(page):
    """A little turned, blurred, badly lit, with noise, saved as JPEG."""
    h, w = page.shape[:2]
    page = cv2.warpAffine(page, cv2.getRotationMatrix2D((w / 2, h / 2), 1.2, 1), (w, h), borderValue=(235,) * 3)
    page = cv2.GaussianBlur(page, (0, 0), 1.0).astype(np.float32)
    light = np.linspace(0.62, 1, w)[None, :, None] * np.linspace(1, 0.8, h)[:, None, None]
    page = np.clip(page * light + random.normal(0, 7, page.shape), 0, 255).astype(np.uint8)
    return cv2.imdecode(cv2.imencode(".jpg", page, [cv2.IMWRITE_JPEG_QUALITY, 70])[1], cv2.IMREAD_COLOR)


def main():
    folder = Path(sys.argv[1] if len(sys.argv) > 1 else tempfile.mkdtemp()).resolve()
    gold = json.loads(Path("test/golden/passages.json").read_text(encoding="utf8"))
    pages, arguments = [], []
    for kind, names in DOCUMENTS.items():
        for name in names:
            document = pdfium.PdfDocument(f"eval/documents/{name}")
            for i in range(min(len(document), 2)):
                image = photo(np.array(document[i].render(scale=DPI / 72, rev_byteorder=False).to_pil().convert("RGB"))[..., ::-1])
                file = folder / f"page{len(pages)}"
                cv2.imwrite(f"{file}.jpg", image)
                Path(f"{file}.bgra").write_bytes(cv2.cvtColor(image, cv2.COLOR_BGR2BGRA).tobytes())
                arguments += [str(file), str(image.shape[1]), str(image.shape[0])]
                truth = set()
                for passage in gold[name]["passages"]:
                    for sentence, page in zip(passage["sentences"], passage["pages"]):
                        if page == i + 1:
                            truth |= words(sentence)
                pages.append((kind, file, image.shape[:2], truth))
    # Outside of the app: inside, dart first builds its libraries, which fails in a folder with spaces.
    shutil.copy("lib/rag/clean.dart", folder)
    (folder / "main.dart").write_text(MAIN, encoding="utf8")
    subprocess.run(["dart", "main.dart", *arguments], cwd=folder, check=True, shell=sys.platform == "win32")

    mode = tesserocr.PSM
    with (
        tesserocr.PyTessBaseAPI(path=MODELS, lang="ara+eng", psm=mode.SINGLE_COLUMN) as both,
        tesserocr.PyTessBaseAPI(path=MODELS, lang="eng", psm=mode.SINGLE_WORD) as english,
    ):
        for kind in DOCUMENTS:
            found = total = numbers = all_numbers = 0
            for _, file, shape, truth in [p for p in pages if p[0] == kind]:
                gray = np.frombuffer(Path(f"{file}.gray").read_bytes(), np.uint8).reshape(shape)
                read = words(read_page(gray, both, english))
                digits = {w for w in truth if w.isdigit()}
                found, total = found + len(truth & read), total + len(truth)
                numbers, all_numbers = numbers + len(digits & read), all_numbers + len(digits)
            print(f"{kind}: words {found / total:.1%}, numbers {numbers} of {all_numbers}")


if __name__ == "__main__":
    main()

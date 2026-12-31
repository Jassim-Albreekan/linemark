"""Text cleaning. display_text() keeps what the reader sees; search_text() is only for keyword search."""

import re
import unicodedata

# Arabic letters saved as shapes ("presentation forms"), and Latin ligatures such as "fi".
_SHAPES = re.compile("[\ufb00-\ufb06\ufb50-\ufdff\ufe70-\ufefc]")
# Control characters, soft hyphen, zero-width characters and direction marks: invisible, and bad for matching.
_INVISIBLE = re.compile("[\x00-\x08\x0b-\x1f\x7f\xad\u200b-\u200f\u202a-\u202e\u2060-\u2069\ufeff\ufffe\uffff]")
_DIACRITICS_AND_TATWEEL = re.compile("[\u0610-\u061a\u064b-\u065f\u0670\u06d6-\u06ed\u0640]")
_SAME_LETTER = str.maketrans("أإآٱى٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹٫٬", "اااا" + "ي" + "0123456789" * 2 + ".,")


def display_text(text: str) -> str:
    # Half of an emoji cannot be saved. Join two halves, and replace a lone one.
    text = text.encode("utf-16", "surrogatepass").decode("utf-16", "replace")
    # Not NFKC on everything: that would turn "m²" into "m2".
    text = _SHAPES.sub(lambda m: unicodedata.normalize("NFKC", m[0]), text)
    return _INVISIBLE.sub("", unicodedata.normalize("NFC", text))


def search_text(text: str) -> str:
    """The same function runs on the documents and on the question, so both sides match."""
    text = _INVISIBLE.sub("", unicodedata.normalize("NFKC", text))
    text = _DIACRITICS_AND_TATWEEL.sub("", text).translate(_SAME_LETTER)
    # PostgreSQL reads "FL-250" as "fl" and "-250", which would not match "FL 250".
    return re.sub(r"(?<=\w)-(?=\w)", " ", text)


def language(text: str) -> str:
    arabic = len(re.findall("[\u0620-\u064a]", text))
    latin = len(re.findall("[A-Za-z]", text))
    letters = sum(c.isalpha() for c in text)
    if (arabic + latin) * 2 < letters or not letters:
        return "other"
    return "ar" if arabic > latin else "en"

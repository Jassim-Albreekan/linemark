"""Prints HTML files to PDF with the installed Microsoft Edge: python scripts/html_to_pdf.py a.html b.html"""

import subprocess
import sys
import tempfile
from pathlib import Path

EDGE = r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe"

for name in sys.argv[1:]:
    page = Path(name).resolve()
    with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as profile:
        subprocess.run([EDGE, "--headless=new", "--disable-gpu", f"--user-data-dir={profile}",
                        "--no-pdf-header-footer", f"--print-to-pdf={page.with_suffix('.pdf')}", page.as_uri()],
                       check=True, capture_output=True, timeout=60)
    print(page.with_suffix(".pdf"))

"""Keep retired development artifacts out of the public web bundle."""

from pathlib import Path
import shutil


root = Path(__file__).resolve().parents[1]

# Flutter can retain files from an earlier web build. Clean both the input
# assets and any existing output; the developer records remain in the repo.
for directory in (root / "web", root / "build" / "web"):
    (directory / "audit.html").unlink(missing_ok=True)
    sources = directory / "source"
    if sources.is_symlink():
        sources.unlink()
    elif sources.is_dir():
        shutil.rmtree(sources)

print("Prepared web assets; development records remain local.")

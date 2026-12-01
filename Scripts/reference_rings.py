"""Capture the six-ring HTML fixture (RingGauge/preview.html) at CSS pixel scale (Chrome and Pillow)."""
import json
import os
import subprocess
from pathlib import Path
from tempfile import TemporaryDirectory
from PIL import Image

root = Path(__file__).resolve().parents[1]
export = root / "design/Mac Utility Line"
scratch = root / ".scratch"
# Four small rings and two large ones in a row, inset and spaced by space-4 (as in ReferenceTests.swift).
tokens = json.loads((export / "tokens.json").read_text())
px = {t["name"]: float(t["value"].removesuffix("px")) for g in ["size", "spacing"] for t in tokens[g]["tokens"]}
inset, small, large = px["space-4"], px["ring-sm"], px["ring-lg"]
crop = (0, 0, int(2 * inset + 4 * small + 2 * large + 5 * inset), int(large + 2 * inset))
scratch.mkdir(exist_ok=True)
chrome = os.environ.get("CHROME", "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome")
with TemporaryDirectory(dir=scratch) as directory:
    work = Path(directory)
    for theme in ["light", "dark"]:
        page = work / "reference.html"
        css = (export / "tokens.css").read_text() + (export / "components/bundle.css").read_text()
        fixture = (export / "components/RingGauge/preview.html").read_text()
        page.write_text(f'<html data-theme="{theme}"><meta charset="utf-8"><style>{css}'
                        'body{margin:0}.mu-stage{width:max-content;min-height:0}</style>' + fixture)
        shot = work / "capture.png"
        subprocess.run([chrome, "--headless", "--disable-gpu", "--no-first-run", "--hide-scrollbars",
                        "--force-device-scale-factor=1", "--force-color-profile=srgb",
                        f"--user-data-dir={work / 'profile'}", "--window-size=800,600",
                        f"--screenshot={shot}", page.as_uri()], check=True, stdout=subprocess.DEVNULL)
        Image.open(shot).crop(crop).save(root / f"Tests/EasyKitTests/References/rings-{theme}.png")

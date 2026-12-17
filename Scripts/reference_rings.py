"""Capture the six-ring HTML fixture (RingGauge/preview.html) at CSS pixel scale (Chrome and Pillow)."""
import json, os, subprocess
from pathlib import Path
from tempfile import TemporaryDirectory
from PIL import Image

root = Path(__file__).resolve().parents[1]
export, scratch = root / "design/Mac Utility Line", root / ".scratch"
tokens = json.loads((export / "tokens.json").read_text())
px = {t["name"]: float(t["value"].removesuffix("px")) for g in ("size", "spacing") for t in tokens[g]["tokens"]}
inset, sm, lg = px["space-4"], px["ring-sm"], px["ring-lg"]
crop = (0, 0, int(7 * inset + 4 * sm + 2 * lg), int(lg + 2 * inset))
scratch.mkdir(exist_ok=True)
chrome = os.environ.get("CHROME", "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome")
css = (export / "tokens.css").read_text() + (export / "components/bundle.css").read_text()
fixture = (export / "components/RingGauge/preview.html").read_text()
with TemporaryDirectory(dir=scratch) as d:
    work = Path(d)
    for theme in ("light", "dark"):
        page, shot = work / "reference.html", work / "capture.png"
        page.write_text(f'<html data-theme="{theme}"><meta charset="utf-8"><style>{css}body{{margin:0}}.mu-stage{{width:max-content;min-height:0}}</style>{fixture}')
        subprocess.run([chrome, "--headless", "--disable-gpu", "--no-first-run", "--hide-scrollbars", "--force-device-scale-factor=1", "--force-color-profile=srgb", f"--user-data-dir={work / 'profile'}", "--window-size=800,600", f"--screenshot={shot}", page.as_uri()], check=True, stdout=subprocess.DEVNULL)
        Image.open(shot).crop(crop).save(root / f"Tests/EasyKitTests/References/rings-{theme}.png")
